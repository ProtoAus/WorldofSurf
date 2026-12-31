#!/usr/bin/env python3
"""
sweep.py -- verify every recording the lobbies index, and store the verdict.

Engine `pm_verify` (Patch 349) replays a finished FTESURF-REC 9 file exactly and
asks the timer's own zone scan where it finishes.  This runs it over the
`replays` ledger and records one verdict per attempt:

    PASS    every sample reproduces and the zones finish the run at its tick
            (stage evidence of an abandoned run: reproduces to its abandon)
    HOLD    something disagrees -- a reason for a human, never an accusation
    REFUSE  out of scope for v1 (old format, resumed, other map ...)
            (NEEDS_OLDER: only an older build can replay it; an answer the run already has stays)
    ERROR   the verifier printed no verdict; retried up to MAX_ERRORS times

surfd owns the table (schema 5, surfd.VERDICTS_SQL).  A PASS as the latest
current non-ERROR verdict drives the public VERIFIED badge (surfd.VER_SQL);
reasons and HOLD stay in this table and the owner's review pages, never in a
public reply.  seen = last attempt, checked = 1 once a terminal verdict (not
ERROR) exists; the owner's re-check sets checked = 0 and replays.recheck_at.

Run from the proto user's crontab under flock.  One verifier process per map,
at idle CPU and IO priority, first in line for the OOM killer (the Pi is
shared).  Each run first does surfd's schema-6 evidence upkeep (evidence_step)
and reads any run receipts it has not read yet (receipt_step).
Usage:  python3 sweep.py [--limit N] [--dry-run]

THE RECEIPT STEP IS STORE-ONLY AND SO IS THIS WHOLE FILE.  It writes `receipts`
and `pubkeys` (schema 7) and moves no badge: nothing in surfd.VER_SQL reads
them.  What a signature is worth, and what a second key under one player's name
means, are policy questions -- a sweeper that started demoting runs on its own
would be answering them in a cron job.
"""

import argparse
import copy
import filecmp
import glob
import hashlib
import io
import ipaddress
import json
import logging
import math
import os
import re
import secrets
import sqlite3
import stat
import subprocess
import sys
import time

# Importing surfd logs "surfd ready" to surfd.log, which would read as a restart
# every five minutes.  A handler already on its logger makes surfd skip its own:
# only warnings, on our stderr.
_quiet = logging.StreamHandler(sys.stderr)
_quiet.setLevel(logging.WARNING)
logging.getLogger("surfd").addHandler(_quiet)

# A raw private-worker launch must refuse before an application import can
# initialize/migrate DATA. Normal cron imports retain their existing behavior.
if __name__ == "__main__" and sys.argv[1:] == ["--similarity-worker"]:
    import simcheck
    if (os.environ.get("_SURFD_SIMILARITY_WORKER") != "1"
            or not simcheck.process_limits_present()):
        sys.exit(2)

import surfd   # one source for DB_PATH, RUNS_DIR, leg_dir and the name checks

GAME = os.environ.get("SURFD_GAME", "/srv/nvme/ftesurf-server/game")
ENGINE = os.environ.get("SURFD_VERIFIER", os.path.join(GAME, "fteqw-svarm64"))
# P3042: the program that replays runs made with the old movement (mover numbers up to 24), for the day ENGINE no
# longer contains it. P3045: set it before ENGINE is one with our own box sweep, which no longer replays numbers below 18.  Empty: ENGINE replays every run.  A script may stand here to start an old build in its own way.
ENGINE_OLD = surfd.setting("SURFD_VERIFIER_OLD", "")      # surfd.env counts too: the guard passes a job PATH, HOME and PYTHONNOUSERSITE only
OLD_MOVER = 24
PROGS = os.path.join(GAME, "ftesurf", "qwprogs.dat")
PORT = int(os.environ.get("SURFD_VERIFY_PORT", "27698"))
# rcptcheck/reccheck/ed25519.  Deployed beside the game rather than beside
# surfd, because they are the tree's readers for the tree's own formats and the
# game directory is what gets updated when a format changes.
TOOLS = os.environ.get("SURFD_TOOLS", os.path.join(GAME, "tools"))
MAP_TIMEOUT = 900        # seconds for one verifier process (all of one map's files)
MAX_ERRORS = surfd.VERIFY_MAX_ERRORS

VERIFY_RE = re.compile(r"^VERIFY (\S+) (PASS|HOLD|REFUSE)\b ?(.*)$")
FINISH_RE = re.compile(r"^ticks ([0-9]{1,10}) rows ([0-9]{1,10})$")

# The simcheck module, resolved once by _simcheck(): (module, why) or (None, why).
# Module-level and not a plain import, because a host without simcheck.py must
# keep running every other step -- the same rule the receipt step's imports follow.
_SIMCHECK = None


class _NoNotable(object):
    """Stands in for simcheck.NOTABLE in the one line that cannot be reached
    without simcheck having imported; a fallback that is never read is still
    better than an AttributeError in the sweep's summary."""
    NOTABLE = 0.95


def ensure_schema(conn):
    # surfd's migrate() already ran at import; a no-op safety net.
    conn.executescript(surfd.VERDICTS_SQL)
    surfd.verdict_metrics(conn)
    conn.commit()


def file_hash(path, algo):
    h = hashlib.new(algo)
    try:
        with open(path, "rb") as f:
            for block in iter(lambda: f.read(1 << 20), b""):
                h.update(block)
    except OSError:
        return "?"
    return h.hexdigest()


def pending(conn, limit):
    # Only ERRORs since the last submission or re-check count against the cap,
    # so a re-check (or an exact-tie resubmission) retries a spent replay.
    return conn.execute(
        """SELECT r.id, r.map, r.map_dir, r.track, r.leg, r.leaf, r.kind, r.runid,
                  r.flags, r.tickrate, r.ticks, r.submitted, r.sha, r.sha_at FROM replays r
           WHERE r.checked = 0 AND r.kind IN ('run', 'evidence')
             AND (SELECT COUNT(*) FROM verdicts v
                  WHERE v.replay_id = r.id AND v.verdict = 'ERROR'
                    AND v.at >= MAX(r.submitted, r.recheck_at)) < ?
           ORDER BY r.recheck_at DESC, r.id LIMIT ?""",
        (MAX_ERRORS, limit)).fetchall()


def relpath(row):
    """The file as pm_verify names it (game-filesystem relative), or None.

    surfd.replay_file makes the checks /api/replay makes before it serves.  A
    kind 'evidence' row's kept copy is under SURFD_KEEP, outside the game tree
    pm_verify reads (Patch 425), so it names the lobby's copy -- the same file
    while the lobby keeps it (a hard link; compared, in case KEEP is a copy)."""
    kept = surfd.replay_file(row)[0]
    if kept is None:
        return None
    gamedir = os.path.realpath(os.path.join(GAME, "ftesurf"))
    if "kind" in row.keys() and row["kind"] == "evidence":
        root = os.path.realpath(surfd.EVIDENCE_DIR)
        sub = os.path.join(row["map_dir"], row["leaf"])
        if not root.startswith(gamedir + os.sep):
            return None
        try:
            if not filecmp.cmp(kept, os.path.join(root, sub), shallow=False):
                return None
        except OSError:
            return None
    else:
        root = os.path.realpath(surfd.RUNS_DIR)
        sub = os.path.join(row["map_dir"], surfd.leg_dir(row["track"], row["leg"]),
                           row["leaf"])
    # pm_verify opens files through the game filesystem, i.e. relative to the
    # gamedir; RUNS_DIR is normally <gamedir>/data/runs.
    base = os.path.relpath(root, gamedir)
    return (base + "/" + sub).replace(os.sep, "/")


# pm_verify's reasons when every earlier check in its verdict chain passed
# (sv_ccmds.c): on a finished run findings, on an abandoned one the expected
# answer -- the zones never end it, or it was abandoned BY a cancel zone, which
# the replay crosses on the file's last input row (measured, p426cl.cfg).
# Exact, so a reworded verifier holds.
NO_FINISH = "no finish: the zones never end this run"
# P3045: pm_verify REFUSEs a run whose movement number ENGINE no longer replays exactly (below 18, or below 25 in a
# program without the old movement). It says nothing about the run, so it never replaces an earlier answer.
NEEDS_OLDER = "needs the older build: "
CANCEL_RE = re.compile(r"^a cancel zone is crossed at row (\d+)$")


def abandoned_pass(row, verdict, reason):
    """(verdict, reason, ticks) for an abandoned evidence file whose replay
    reproduced to the abandon, else None.  pm_verify does not read `abandon`."""
    if verdict != "HOLD" or row["kind"] != "evidence":
        return None
    meta = surfd._rec_meta(surfd.replay_file(row)[0] or "")
    if meta is None or not meta[2] or meta[1] < 0:
        return None
    cancel = CANCEL_RE.match(reason)
    if reason == NO_FINISH:
        how = "the replay reproduces to there"
    elif cancel and meta[5] > 0 and int(cancel.group(1)) == meta[5] - 1:
        how = "by the cancel zone its replay crosses on the last row"
    else:
        return None
    return ("PASS", "abandoned at tick %d; %s (pm_verify: %s)" % (meta[1], how, reason),
            meta[1])


def row_check(row, verdict, reason):
    """(verdict, reason): a run's file must describe the row a PASS would badge
    -- a row filed while its file was absent was bound to nothing (Patch 425
    review round 5).  A mismatch is HOLD; evidence rows were checked when
    indexed."""
    if row["kind"] != "run":
        return verdict, reason
    meta = surfd._rec_meta(surfd.replay_file(row)[0] or "")
    if meta is None:
        return verdict, reason
    hdr = dict(meta[0])
    if row["runid"] in ("", "-"):
        hdr.pop("runid", None)            # sent none (a TF_SHADOW continuation)
    bad = surfd._rec_disagrees(hdr, row["map"], row["track"], row["leg"],
                               row["runid"], row["flags"], row["tickrate"])
    if not bad:
        return verdict, reason
    return "HOLD", "the file does not describe this row: %s (pm_verify %s%s)" % (
        bad, verdict, ": " + reason if reason else "")


def source_sha(path):
    """Fresh bytes, not the filing cache. An unstable/unreadable read is unknown.

    This fences ordinary replacement around a verifier attempt, not a hostile
    host changing and restoring its input wholly inside the engine's window.
    """
    if not path:
        return None

    def key(st):
        return (st.st_dev, st.st_ino, st.st_size, st.st_mtime_ns, st.st_ctime_ns)

    try:
        with open(path, "rb") as fh:
            before = key(os.fstat(fh.fileno()))
            h = hashlib.sha256()
            for chunk in iter(lambda: fh.read(1 << 20), b""):
                h.update(chunk)
            if key(os.fstat(fh.fileno())) != before:
                return None
        if key(os.stat(path)) != before:
            return None
        return h.hexdigest()
    except OSError:
        return None


def recording_mover(path):
    """The mover number in the header's movement pin of a game-relative recording, or None when it states none."""
    try:
        with open(os.path.join(GAME, "ftesurf", *path.split("/")), "rb") as fh:
            for _ in range(200):
                line = fh.readline(8192)
                if not line or line.split(b" ", 1)[0] in (b"end", b"in", b"cp"):
                    return None
                if line.startswith(b"pmpin "):
                    m = re.search(rb" pmsrcver=([0-9]+)(?:\s|$)", line)
                    return int(m.group(1)) if m else None
    except OSError:
        pass
    return None


def verifier_for(path):
    """The program that replays this recording."""
    if ENGINE_OLD and (recording_mover(path) or 0) <= OLD_MOVER:
        return ENGINE_OLD
    return ENGINE


def verifier_source_sha(row, path):
    # Evidence has two copies: the engine reads the lobby's, row/stage checks
    # read KEEP. Both must describe the same bytes, before AND after the attempt.
    sha = source_sha(os.path.join(GAME, "ftesurf", *path.split("/")))
    if row["kind"] == "evidence":
        if source_sha(surfd.replay_file(row)[0]) != sha:
            return None
    return sha


def stage_check(conn, row, verdict, reason):
    """(verdict, reason) with the stage rows of the replay's run checked against
    the recording's `stagepost` records (pm_verify vouches for the trajectory,
    never for a stage row's number).  A mismatch is NOTED, never a verdict: a
    stage row is anyone's to post with the key, and it must not be able to take
    an honest recording's badge (Patch 425 review round 2)."""
    why = surfd.stage_binding(conn, row["id"], surfd.replay_file(row)[0])
    return verdict, ("%s; %s" % (reason, why) if reason else why) if why else reason


def parse(lines):
    """VERIFY lines -> {path: (verdict, reason, ticks)}."""
    out = {}
    for ln in lines:
        m = VERIFY_RE.match(ln.strip())
        if not m:
            continue
        path, verdict, reason = m.group(1), m.group(2), m.group(3).strip()
        if path in out:
            out[path] = ("ERROR", "ambiguous duplicate VERIFY lines", -1)
            continue
        t = FINISH_RE.fullmatch(reason) if verdict == "PASS" else None
        ticks = surfd.strict_int(t[1], 0, surfd.MAX_TICKS) if t else None
        if t and surfd.strict_int(t[2], 0, surfd.MAX_TICKS) is None:
            ticks = None
        out[path] = (verdict, reason, ticks if ticks is not None else -1)
    return out


def parse_sources(lines):
    """Trusted runner output -> one pre-verdict loaded-buffer SHA per path."""
    out, finished = {}, set()
    for raw in lines:
        line = re.sub(r"\^(?:[0-9]|x[0-9a-fA-F]{3})", "", raw.strip())
        verdict = VERIFY_RE.match(line)
        if verdict:
            finished.add(verdict[1])
            continue
        prefix = re.match(r"^VERIFY-SOURCE\s+(\S+)(?:\s|$)", line)
        if not prefix:
            continue
        path = prefix[1]
        full = re.fullmatch(r"VERIFY-SOURCE\s+\S+\s+SHA256\s+([0-9a-f]{64})", line)
        out[path] = full[1] if full and path not in out and path not in finished else None
    return out


def authenticated_sources(lines, challenge):
    """Only a fresh native INPUT report may create a normalized SOURCE line.

    Console/map text cannot supply a normalized binding directly. The challenge
    authenticates report origin within the trusted verifier process, not its OS.
    """
    out = []
    for raw in lines:
        line = re.sub(r"\^(?:[0-9]|x[0-9a-fA-F]{3})", "", raw.strip())
        if line.startswith("VERIFY-SOURCE"):
            continue
        prefix = re.match(r"^VERIFY-INPUT\s+(\S+)(?:\s|$)", line)
        if prefix:
            full = re.fullmatch(r"VERIFY-INPUT\s+\S+\s+SHA256\s+([0-9a-f]{64})\s+CHALLENGE\s+(b[0-9a-f]{32})", line)
            digest = full[1] if full and full[2] == challenge else "INVALID"
            out.append("VERIFY-SOURCE %s SHA256 %s" % (prefix[1], digest))
        else:
            out.append(raw)
    return out


def parse_counts(lines):
    """Observe counts only within the engine's matching pm_recsim/VERIFY section."""
    out, active, observation, seen = {}, None, None, False
    for raw in lines:
        line = re.sub(r"\^[0-9]", "", raw).strip()
        header = re.fullmatch(r"pm_recsim\s+(\S+)", line)
        if header:
            active, observation, seen = header[1], None, False
            continue
        verdict = VERIFY_RE.match(line)
        if verdict:
            path = verdict[1]
            out[path] = observation if active == path and path not in out else None
            active, observation, seen = None, None, False
            continue
        if active is None or not line.startswith("counts "):
            continue
        if seen:
            observation = None  # ambiguous duplicate, not an invented measurement
            continue
        seen = True
        if line == "counts    none -- the client predates Patch 376":
            observation = {"version": 1, "state": "no_records", "records": 0}
            continue
        good = re.fullmatch(r"counts\s+(\d{1,10}) record\(s\): what the input ring delivered is what the view read", line)
        bad = re.fullmatch(r"counts\s+(\d{1,10}) of (\d{1,10}) record\(s\) disagree, first at row (\d{1,10}) \(read - ring [-+\d.eE]{1,32} [-+\d.eE]{1,32}\)", line)
        if good and 0 < int(good[1]) <= 2**31-1:
            observation = {"version": 1, "state": "measured", "records": int(good[1]), "disagree": 0}
        elif bad and 0 < int(bad[1]) <= int(bad[2]) <= 2**31-1 and int(bad[3]) <= 2**31-1:
            observation = {"version": 1, "state": "measured", "records": int(bad[2]),
                           "disagree": int(bad[1]), "first_row": int(bad[3])}
    return out


def _oom_first():
    # Raising our own oom_score_adj needs no privilege: if the box runs short,
    # the verifier dies before a lobby or the co-tenant does.
    try:
        with open("/proc/self/oom_score_adj", "w") as f:
            f.write("1000")
    except OSError:
        pass


def run_verifier(map_dir, paths, program=None):
    """One headless server: load the map once, verify every file, quit."""
    cmd = ["nice", "-n", "19", "ionice", "-c", "3", program or ENGINE, "-basedir", GAME,
           "+set", "sv_public", "0", "+set", "sv_port", str(PORT),
           "+set", "rec_enable", "0", "+set", "lobby_master", "",
           "+map", map_dir, "+wait", "+wait", "+wait"]
    challenge = "b" + secrets.token_hex(16)
    for p in paths:
        cmd += ["+pm_verify", p, challenge]
    cmd += ["+quit"]
    try:
        # The guard's explicit inheritable lease must cover native work too.
        # Ordinary descriptors remain CLOEXEC, as for the similarity child.
        res = subprocess.run(cmd, cwd=GAME, capture_output=True, text=True,
                             errors="replace", timeout=MAP_TIMEOUT,
                             preexec_fn=_oom_first, close_fds=False)
        if res.returncode != 0:
            return ["sweep: verifier exited unsuccessfully (%d)" % res.returncode]
        return authenticated_sources(res.stdout.splitlines() + res.stderr.splitlines(), challenge)
    except (subprocess.TimeoutExpired, OSError) as exc:
        return ["sweep: verifier failed: %s" % exc]


def record(conn, rid, verdict, reason, ticks, engine, progs, t0, counts_metrics=None,
           recording_sha256=""):
    kept = (verdict == "REFUSE" and reason.startswith(NEEDS_OLDER) and conn.execute(
        "SELECT 1 FROM verdicts v JOIN replays p ON p.id = v.replay_id WHERE p.id = ? AND v.verdict <> 'ERROR'"
        " AND v.at >= p.submitted LIMIT 1", (rid,)).fetchone())    # surfd.VER_SQL's "current"
    if not kept:
        conn.execute(
            "INSERT INTO verdicts (replay_id, verdict, reason, ticks, engine, progs, at,"
            " counts_metrics, recording_sha256) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
            (rid, verdict, reason[:300], ticks, engine, progs, t0,
             json.dumps(counts_metrics, sort_keys=True, separators=(",", ":")) if counts_metrics else "",
             recording_sha256))
    # A row resubmitted (exact tie) or re-checked after t0 stays pending.
    done = "" if verdict == "ERROR" else ", checked = 1"
    conn.execute("UPDATE replays SET seen = ?" + done + " WHERE id = ?"
                 " AND submitted <= ? AND recheck_at <= ?", (t0, rid, t0, t0))


def sweep(conn, limit, runner=None, now=None):
    """Verify up to `limit` unchecked replays.  -> {verdict: count}."""
    runner = runner or run_verifier
    ensure_schema(conn)
    # Every verdict is stamped t0, taken before pending() reads the rows, so a
    # tie landing mid-run is newer (not current: at < submitted).  The -1 covers
    # one landing in t0's own second.
    t0 = now if now is not None else int(time.time()) - 1
    engines = {program: file_hash(program, "md5") for program in {ENGINE, ENGINE_OLD or ENGINE}}
    engine = engines[ENGINE]
    progs = file_hash(PROGS, "sha256")
    counts = {}
    bymap = {}
    for row in pending(conn, limit):
        path = relpath(row)
        if path is None:
            why = ("evidence file missing, or not under the game tree the verifier reads"
                   if row["kind"] == "evidence" else "file missing or unusable name")
            v, why = stage_check(conn, row, "REFUSE", why)
            with conn:
                record(conn, row["id"], v, why, -1, engine, progs, t0)
            counts[v] = counts.get(v, 0) + 1
            continue
        sha = verifier_source_sha(row, path)
        reason = None
        if sha is None:
            reason = "recording source unavailable before verification"
        elif row["sha"] and row["sha_at"] == row["submitted"] and sha != row["sha"]:
            reason = "recording differs from submitted bytes; refile required"
        if reason:
            with conn:
                record(conn, row["id"], "ERROR", reason, -1, engine, progs, t0)
            counts["ERROR"] = counts.get("ERROR", 0) + 1
            continue
        bymap.setdefault((row["map_dir"], verifier_for(path)), []).append((row, path, sha))

    for (map_dir, program), items in sorted(bymap.items()):
        engine = engines[program]
        paths = [p for _, p, _ in items]
        lines = list(runner(map_dir, paths) if program == ENGINE else runner(map_dir, paths, program))
        verdicts, observations, inputs = parse(lines), parse_counts(lines), parse_sources(lines)
        for row, path, sha in items:
            v, reason, ticks = verdicts.get(path, ("ERROR", "no VERIFY line", -1))
            measured = observations.get(path)
            if v != "ERROR":
                if inputs.get(path) != sha:
                    reason = ("verifier consumed bytes differ from admitted recording" if inputs.get(path)
                              else "verifier has no unambiguous loaded-input binding")
                    v, ticks, measured = "ERROR", -1, None
            # A trajectory PASS alone cannot badge a different indexed duration.
            # Evidence/abandon promotion has its own contract, not a board time.
            if row["kind"] == "run" and v == "PASS":
                if ticks < 0:
                    v, reason = "ERROR", "verifier PASS has no usable finish duration"
                    measured = None
                elif ticks != row["ticks"]:
                    v, reason = "HOLD", "verified finish ticks %d != indexed ticks %d" % (ticks, row["ticks"])
            v, reason, ticks = abandoned_pass(row, v, reason) or (v, reason, ticks)
            if v != "ERROR":
                v, reason = row_check(row, v, reason)
                v, reason = stage_check(conn, row, v, reason)
            if verifier_source_sha(row, path) != sha:
                v, reason, ticks = "ERROR", "recording changed or became unavailable during verification", -1
                measured = None
            # Only an accepted terminal with matching native input and both
            # source fences can bind this attempt. Never copy a filing hash or
            # reconstruct history; pre-verifier refusals/ERRORs stay unknown.
            # Hashing/row checks stay outside the completed observation's lock.
            with conn:
                record(conn, row["id"], v, reason, ticks, engine, progs, t0, measured,
                       recording_sha256=sha if v != "ERROR" else "")
            counts[v] = counts.get(v, 0) + 1
    return counts


class ReceiptIdentityChanged(Exception):
    """The path no longer describes the receipt whose observation we stored."""


# P1873: failed inspections of one replaced source before it is given up on (an hour of passes).
REPLACE_TRIES = 12


def replaced_outcome(got, kind):
    """P1873: a replaced .view/.hid's own join findings only.  Receipt-level faults (signature,
    ticks) and other sources' findings are not this file's."""
    bad = (got[17] if len(got) > 17 else {}).get(kind)
    if bad:
        return "differs from the signed digest" if " hashes to " in bad else bad
    if kind == "hid":
        return "matches the signed digest; journal %s%s" % (got[6] or "unread", ": " + got[7] if got[7] else "")
    return "matches the signed digest"


def _rec_outcome(path, data, runid, ticks):
    """P1873: a replaced .rec described, never judged: equal ticks do not prove the same finish
    (Patch 426 keeps the runid across re-finishes).  `ticks` is the receipt's stored finish.
    None when the file is another run's recording."""
    head = {}
    for line in io.StringIO(data.decode("utf-8", "replace"), newline=None):
        if line.strip() == "begin":
            break
        key, _sp, value = line.strip().partition(" ")
        head[key] = value
    if head.get("runid", "") != runid:
        return None
    if TOOLS not in sys.path:
        sys.path.insert(0, TOOLS)
    try:
        import reccheck
        rec = reccheck.check_rec(path, data=data)
    except Exception:
        rec = None
    abandoned = getattr(rec, "info", {}).get("abandoned") if rec is not None else None
    if abandoned is not None:
        what = "an abandon row (%d ticks)" % abandoned
    elif rec is None or not rec.ok or rec.finish_ticks is None:
        what = "no readable finish"
    elif rec.finish_ticks == ticks:
        what = "finish %d ticks" % rec.finish_ticks
    else:
        what = "a different finish or abandon (%d ticks)" % rec.finish_ticks
    signed = ("%d ticks" % ticks if ticks > 0 else "abandon (0)" if ticks == 0
              else "unkept (-1)" if ticks == -1 else "unknown")
    return ("replaced after it was checked: %s vs the receipt's %s; equal ticks do not prove "
            "the same finish" % (what, signed))


def stat_print(st):
    """P1873: a checked source's size, mtime_ns, ctime_ns and inode as one sweepmeta integer (>= 1).
    A KEEP hard link (Patch 425) moves ctime once; the content hash then refreshes it unjudged."""
    digest = hashlib.sha256(b"%d %d %d %d" % (st.st_size, st.st_mtime_ns, st.st_ctime_ns,
                                              st.st_ino)).digest()
    return (int.from_bytes(digest[:8], "big") >> 1) or 1


def _stat(path):
    try:
        return os.stat(path)
    except OSError:
        return None


def _fence(st):
    return (st.st_dev, st.st_ino, st.st_size, st.st_mtime_ns, st.st_ctime_ns)


def _hash_print(path):
    """(sha256 hex, stat_print, ctime) of a regular file read under one stat fence, else None."""
    try:
        with open(path, "rb") as fh:
            st = os.fstat(fh.fileno())
            h = hashlib.sha256()
            for chunk in iter(lambda: fh.read(1 << 20), b""):
                h.update(chunk)
            if _fence(os.fstat(fh.fileno())) != _fence(st):
                return None
        if _fence(os.stat(path)) != _fence(st) or not stat.S_ISREG(st.st_mode):
            return None
    except OSError:
        return None
    return h.hexdigest(), stat_print(st), st.st_ctime


def _rec_candidates(game, mapname):
    # rcptcheck.join_rec's search, path for path.
    hits = glob.glob(os.path.join(game, "data", "evidence", mapname, "*.rec"))
    for leg in ("main", "stage_*", "bonus_*"):
        hits += glob.glob(os.path.join(game, "data", "runs", mapname, leg, "*.rec"))
    return hits


def _rec_head_runid(path):
    """The runid a .rec header names ("" for none), or None when the bounded hint read cannot tell.
    OSError propagates.  Hints only, not another recording parser."""
    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        head = {}
        for _ in range(64):
            line = fh.readline(4096)
            if not line or len(line) == 4096:
                return None
            if line.strip() == "begin":
                return head.get("runid", "")
            key, _sp, value = line.strip().partition(" ")
            head[key] = value
    return None


def _checked_sources(r, base, kinds, before):
    """{kind: (path, sha256, print, ctime)} for each source this read captured.  The print is the
    pre-read stat, and 0 when the file was not the same one after the read: which bytes is unknown."""
    out = {}
    for kind in kinds:
        if kind == "rec":
            path, data = r.recpath, r.recdata
        else:
            path = base + "." + kind
            data = r.file_bytes.get(path)
        if not isinstance(data, bytes) or path not in before:
            continue
        pre, post = before[path], _stat(path)
        same = (pre is not None and post is not None and pre.st_size == len(data)
                and _fence(pre) == _fence(post))
        out[kind] = (path, hashlib.sha256(data).hexdigest(), stat_print(pre) if same else 0,
                     pre.st_ctime if pre is not None else float("inf"))
    return out


def _print_key(rel, digest, src):
    return "receipt_print:%s|%s|%s" % (rel, digest, src)


def _parse_print(k):
    """receipt_print:<rcpt>|<sha256 or ->|<src> -> (rel, digest, src)."""
    rel, _bar, rest = k[len("receipt_print:"):].partition("|")
    digest, _bar, src = rest.partition("|")
    return rel, digest, src


def keep_prints(conn, rel, sources):
    """Store what a completed read checked (scheduling only): per source, the sha256 of the bytes
    judged and stat_print, 0 = look again, -n = n failed inspections of a change.  One rec per receipt:
    the one joined.  A map directory named with '|' is not watched (the key would not parse)."""
    if "|" in rel:
        return
    prefix = "receipt_print:%s|" % rel
    have = [k for (k,) in conn.execute("SELECT k FROM sweepmeta WHERE substr(k, 1, ?) = ?",
                                       (len(prefix), prefix))]
    for kind, (path, digest, value, _ctime) in sources.items():
        src = "rec:" + os.path.abspath(path) if kind == "rec" else kind
        for k in have:
            old = _parse_print(k)[2]
            if old == src or (kind == "rec" and old.startswith("rec:")):
                conn.execute("DELETE FROM sweepmeta WHERE k = ?", (k,))
        conn.execute("INSERT OR REPLACE INTO sweepmeta (k, v) VALUES (?, ?)",
                     (_print_key(rel, digest, src), value))


def receipt_identity(r):
    # Bind the ordered signed message AND join-driving unsigned head keys,
    # including pub/signature. Formatting alone does not change parsed values.
    data = json.dumps(["FTESURF-receipt-identity-v1", r.first, r.head, r.signed, r.faults],
                      sort_keys=True, separators=(",", ":"), ensure_ascii=True)
    return "v1:" + hashlib.sha256(data.encode("ascii")).hexdigest()


def server_allowlist():
    """(hosts, ports, lan, why) from SURFD_RCPT_HOSTS / SURFD_RCPT_PORTS /
    SURFD_RCPT_LAN: literal addresses and port numbers, comma-separated, read each
    pass.  Hosts unset or empty: not configured.  One entry that does not parse
    turns the check off and says why, rather than faulting honest receipts on a typo.
    """
    hosts, ports, lan = set(), set(), set()
    for key, into in (("SURFD_RCPT_HOSTS", hosts), ("SURFD_RCPT_LAN", lan)):
        for part in (surfd.setting(key) or "").split(","):
            part = part.strip()
            if part:
                try:
                    ipaddress.ip_address(part.strip("[]"))
                except ValueError:
                    return None, None, None, "%s entry %r is not an address" % (key, part[:40])
                into.add(part)
    for part in (surfd.setting("SURFD_RCPT_PORTS") or "").split(","):
        part = part.strip()
        if part:
            if not re.fullmatch(r"[0-9]{1,5}", part) or not 0 < int(part) < 65536:
                return None, None, None, "SURFD_RCPT_PORTS entry %r is not a port" % part[:40]
            ports.add(int(part))
    if not hosts:
        return None, None, None, ""
    return frozenset(hosts), frozenset(ports) or None, frozenset(lan) or None, ""


def join_account_key(r, conn):
    """ROADMAP 14.3 b: a run credited to an account and signed by a key that is
    not one of that account's is a receipt fault (admin-only, as all are).

    The account's keys: keylinks, plus installs and this run's runpins (keys
    linked when an account run was posted; an unlink deletes only keylinks).
    No account credited, no tables, a read error: a note, never a fault.
    """
    runid, pub = r.head.get("runid", ""), r.head.get("pub", "")
    if r.ok is not True or not runid or not pub:
        return                  # a key that did not sign names nobody
    try:
        have = {row[0] for row in conn.execute(
            "SELECT name FROM sqlite_master WHERE type = 'table' AND name IN"
            " ('accounts', 'keylinks', 'installs', 'runpins', 'replays', 'runs')")}
        if not {"accounts", "keylinks", "replays"} <= have:
            r.note("account key not checked: no account tables here")
            return
        credited = [row[0] for row in conn.execute(
            "SELECT DISTINCT q.player FROM replays q JOIN accounts a ON a.steamid = q.player"
            " WHERE q.runid = ? AND q.kind IN ('run', 'evidence')", (runid,))]
        if not credited and "runs" in have:
            # A board row without a recording row.  runs has no runid index; the
            # tier terms let runs_live (its NOT IN) serve (tier, player): 34 ms a
            # receipt by runs_player at 50 accounts x 3,000 imported rows, ~0 here.
            tiers = surfd.TIERS + tuple(surfd.accounts.BAN_TIER + t for t in surfd.TIERS)
            credited = [row[0] for row in conn.execute(
                "SELECT a.steamid FROM accounts a WHERE EXISTS (SELECT 1 FROM runs r"
                " WHERE r.tier IN (%s) AND r.tier NOT IN (%s) AND r.player = a.steamid"
                " AND r.runid = ?)" % (", ".join("?" * len(tiers)),
                                        ", ".join("'%s'" % t for t in surfd.TIERS_IMPORTED)),
                tiers + (runid,))]
        if not credited:
            r.note("account key not checked: no account is credited with this run")
            return
        for sid in credited:
            sql, args = ["SELECT 1 FROM keylinks WHERE steamid = ? AND pub = ?"], [sid, pub]
            if "installs" in have:
                sql.append("SELECT 1 FROM installs WHERE steamid = ? AND pub = ?")
                args += [sid, pub]
            if "runpins" in have:
                sql.append("SELECT 1 FROM runpins WHERE runid = ? AND player = ? AND why = '' AND pub = ?")
                args += [runid, sid, pub]
            if conn.execute(" UNION ALL ".join(sql) + " LIMIT 1", args).fetchone():
                continue
            other = conn.execute("SELECT steamid FROM keylinks WHERE pub = ?", (pub,)).fetchone()
            r.fault("the receipt's key %s... is not one of account %s's keys (%s)"
                    % (pub[:16], sid, "linked to account %s" % other[0] if other
                       else "linked to no account"))
            return
        r.note("the receipt's key is one of the credited account's")
    except sqlite3.Error as exc:
        r.note("account key not checked: %r" % exc)


def standin_install(r, conn, signed_at):
    """P1923: had this receipt's run's install signed with its key before the receipt was signed?  The
    run's install is runpins.install (run_identity pins one per runid/map/track at the run's first post,
    which lands before the receipt); `installs` holds (install, key) pairs, first_at when surfd first saw
    one, from runs whose connection proved the key on our address.  -> "known", "unknown" (no runpins row
    counts: the read already waited EVIDENCE_SETTLE) or "unreadable" (a read error: not a measurement)."""
    runid, mapname, pub = r.head.get("runid", ""), r.head.get("map", ""), r.head.get("pub", "")
    if r.ok is not True or not runid or not pub:
        return "unknown"
    try:
        have = {row[0] for row in conn.execute(
            "SELECT name FROM sqlite_master WHERE type = 'table' AND name IN ('runpins', 'installs')")}
        if have != {"runpins", "installs"}:
            return "unknown"
        pinned = [row[0] for row in conn.execute(
            "SELECT DISTINCT install FROM runpins WHERE runid = ? AND map = ?", (runid, mapname))]
        if not pinned:
            return "unknown"
        return "known" if conn.execute(
            "SELECT 1 FROM installs WHERE pub = ? AND first_at < ? AND install IN (%s) LIMIT 1"
            % ", ".join("?" * len(pinned)), [pub, signed_at] + pinned).fetchone() else "unknown"
    except sqlite3.Error:
        return "unreadable"


def _join_view_refused(r, path):
    """P1704: the collector refuses a view that is not the one the receipt signed and keeps the first offer as
    <runid>.viewrefused (an honest client cannot send one: rec_sign's pin, the statement's server). The netchan route
    stored such a view and this read it as a digest FAULT; so it still is. True when it applied."""
    base = os.path.splitext(path)[0]
    if os.path.exists(base + ".view") or not os.path.isfile(base + ".viewrefused"):
        return False
    r.fault("a view that is not the sidecar the receipt signed was offered and refused (%s)"
            % os.path.basename(base + ".viewrefused"))
    r.digest_bad["view"] = r.faults[-1]
    r.angles = "FAULT"
    r.angles_detail = "not the sidecar the receipt signed: offered to the collector and refused"
    return True


def read_receipt(path, journal_only=False, expected_identity=None, expected_pub=None,
                 view_only=False, defer_view=False, rec_only=False,
                 server_allow=None, accounts=None, replaced=None):
    """One receipt, fully joined -- or, with journal_only, the signature,
    sibling digests and journal. Optional new-schema REC authority is observed
    separately: a pruned REC cannot move the historical receipt verdict.
    -> (verdict, pub, map, angles, reason, sig, journal, journal_reason, owed,
        partial, identity, view_missing, rec_missing, angles_reason, journal_metrics, ticks,
        sources, digest_bad), or None. `sources` is _checked_sources() for this mode; `digest_bad`
    {kind: fault} for siblings that are not the signed bytes. view_only checks the view and
    recording/angles without observing HID. `view_missing` is a captured absence,
    not a later stat. `sig` is 1 when the signature verified, which a FAULT for any other
    reason can still have; `owed` is 1 when the journal is ABSENT and the
    receipt signs a kept one's digest, i.e. it may still be uploading.
    `server_allow` (server_allowlist()[:3]) and `accounts` (a connection) feed
    the full read's address and account-key joins; partial rereads skip both.
    `replaced` (P1873: "view" or "hid") reads that one changed source alone.

    IMPORTED INSIDE THE FUNCTION so that a host without the tools deployed runs
    the verification it has always run.  This step is an addition to the sweep,
    never a precondition for it: the first version imported at module scope and
    would have taken every lobby's verdict sweep down with it on any box where
    game/tools was not there yet, which is every box until the day it is.
    """
    if TOOLS not in sys.path:
        sys.path.insert(0, TOOLS)
    import rcptcheck

    r = rcptcheck.read(path)
    if r.ioerror:
        return None             # retry a read failure, never store it as evidence
    identity = receipt_identity(r)
    if ((expected_identity and identity != expected_identity) or
            (expected_pub is not None and r.head.get("pub", "") != expected_pub)):
        # Before ANY joins: a replacement's signature cannot authorize content
        # under the original receipt's historical key attribution.
        raise ReceiptIdentityChanged("receipt identity changed; reread deferred")
    # P1873: stat before any sibling is captured, so a print never describes later bytes.
    kinds = (("hid",) if journal_only else ("view",) if replaced == "view"
             else ("view", "rec") if (view_only or rec_only) else ("view", "hid", "rec"))
    base = os.path.splitext(path)[0]
    before = {base + "." + k: _stat(base + "." + k) for k in kinds if k != "rec"}
    if "rec" in kinds:
        before.update((p, _stat(p)) for p in _rec_candidates(rcptcheck.GAME, r.head.get("map", "")))
    if view_only or rec_only:
        # A newly available pair is the only new source. No HID read/content join,
        # and no replacement of the original signature or signing observation.
        if replaced == "view":
            pass    # P1873: the signed digest judges it; the current .rec may be a later finish
        else:
            rcptcheck.join_rec(r)
        if rec_only and not r.recpath:
            return None  # discovery was only a hint; no selected bytes measured
        if rec_only:
            rcptcheck.join_ticks(r)
        observed = list(r.faults)
        rcptcheck.join_uploaded(r, {"hid": True})  # exclude the unrelated sibling
        observed.extend(f for f in r.digest_bad.values() if f not in observed)
        rcptcheck.join_angles(r, {})
        refused = view_only and _join_view_refused(r, path)
        if refused:
            observed.append(r.faults[-1])
        deferred = r.ioerror or (view_only and not refused
                                 and r.file_bytes.get(os.path.splitext(path)[0] + ".view", False) is None)
        if deferred and not observed:
            return None
        faults = observed if deferred else r.faults
        verdict = "FAULT" if faults or r.ok is not True else "VALID"
        return (verdict, r.head.get("pub", ""), r.head.get("map", ""),
                r.angles, faults[0][:300] if faults else "", 1 if r.ok is True else 0,
                "", "", 0, deferred, identity,
                r.file_bytes.get(os.path.splitext(path)[0] + ".view", False) is None, not r.recpath,
                r.angles_detail[:1000], "", signed_ticks(rcptcheck, r),
                _checked_sources(r, base, kinds, before), dict(r.digest_bad))
    if not journal_only:
        rcptcheck.join_rec(r)
        rcptcheck.join_ticks(r)
    rcptcheck.join_hid(r)
    observed = list(r.faults)
    # A separately scheduled missing view must not block a ready journal.
    rcptcheck.join_uploaded(r, {"view": True} if journal_only and defer_view else {})
    if r.ioerror:
        # An unread sibling is not a fault, but must not erase an independent
        # signature/recording/digest fault already observed on this read.
        observed.extend(f for f in r.digest_bad.values() if f not in observed)
        if journal_only or not observed:
            return None
        journal = "FAULT" if "hid" in r.digest_bad else "PENDING"
        detail = ("not the journal the receipt signed: %s" % r.digest_bad["hid"]
                  if journal == "FAULT" else "signed sibling read deferred after I/O")
        return ("FAULT", r.head.get("pub", ""), r.head.get("map", ""),
                "BLIND", observed[0][:300], 1 if r.ok is True else 0,
                journal, detail[:300], 0, True, identity, False, False,
                "angle check deferred after signed sibling I/O; no angle measurement", "", signed_ticks(rcptcheck, r), {}, {})
    if not journal_only:
        rcptcheck.join_angles(r, {})
    refused = not journal_only and _join_view_refused(r, path)
    # THE JOURNAL'S CONTENTS, and the reason this line is here rather than in a
    # tool nobody runs.  join_hid checks the digest the signature commits to and
    # join_uploaded hashes the sibling file against it, so "is this the journal
    # the client signed" was answered -- but "could this journal have been
    # produced by a real device" was asked by hidcheck.py and hidcheck.py HAD NO
    # CALLER OUTSIDE tools/ AND cfg/test/.  Every input check the tree built
    # (the angle identity on both axes, the injection counters, the counts join,
    # the device-provenance table) ran only when an operator typed a path.
    rcptcheck.join_journal(r)
    join_journal_authority(r, rcptcheck, discover_rec=journal_only)
    if "hid" in r.digest_bad:
        # The file read is not the journal that was signed, so what its content
        # says is about some other journal (review of 70f1ea3).
        r.journal = "FAULT"
        r.journal_detail = "not the journal the receipt signed: %s" % r.digest_bad["hid"]
    if journal_only and replaced is None:
        late_journal_angles(r, rcptcheck)
    settle = getattr(rcptcheck, "settle_angles", None)     # P1872: after every journal override above
    if settle is not None:
        settle(r)
    if not journal_only:
        # LAST: only the first fault is stored, and any fault stops the journal
        # custody above, so these must not displace or block tamper evidence.
        # getattr: game/tools can lag a surfd generation, and an AttributeError
        # here would fail the whole receipt step every pass.
        allowed = getattr(rcptcheck, "join_server_allowed", None)
        if allowed is not None:
            known = {}
            stand_in = getattr(rcptcheck, "stand_in", None)
            got_server = rcptcheck.signed_get(r, "server")
            if (server_allow and server_allow[0] and accounts is not None and stand_in is not None
                    and stand_in(got_server)):
                # The port rules first: a stand-in failing them faults now, with no database read.
                _host, port, _shaped = rcptcheck.split_server(got_server)
                sv = (r.head.get("svport") or "").strip()
                if (not sv or sv == port) and (not server_allow[1] or int(port) in server_allow[1]):
                    try:
                        signed_at = int(os.path.getmtime(path))     # the lobby writes it at the run's end
                    except OSError:
                        return None
                    state = standin_install(r, accounts, signed_at)
                    if state == "unreadable" and not r.faults:
                        return None     # a read error is not a measurement: read again, store nothing
                    if state == "known":
                        known = {"known_install": True}
            allowed(r, *(server_allow or (None, None, None)), **known)
        if accounts is not None:
            join_account_key(r, accounts)
    verdict = "VALID" if (r.ok is True and not r.faults) else "FAULT"
    # P1923: a VALID row's reason is only ever the address join's note (a stand-in tied to a known install
    # key, a LAN address); admin shows a VALID row with a reason as "address unmeasured".
    reason = r.faults[0] if r.faults else (getattr(r, "server_note", "") if verdict == "VALID" else "")
    return (verdict, r.head.get("pub", ""), r.head.get("map", ""),
            r.angles, reason[:300], 1 if r.ok is True else 0,
            r.journal, (r.journal_detail or "")[:300],
            1 if getattr(r, "journal_owed", False) else 0, False, identity,
            not journal_only and not refused and r.file_bytes.get(os.path.splitext(path)[0] + ".view", False) is None,
            not journal_only and not r.recpath, r.angles_detail[:1000],
            json.dumps(r.journal_metrics, sort_keys=True, separators=(",", ":"), allow_nan=False)
            if r.journal_metrics is not None else "", signed_ticks(rcptcheck, r),
            _checked_sources(r, base, kinds, before), dict(r.digest_bad))


def signed_ticks(rcptcheck, r):
    """P1868: the finish the receipt's run ended at by the server's own count (`svticks`; -1 unkept, 0 abandon),
    or -2 when it states none.  Not the client's signed copy (review 1: a mismatching one hid the receipt's FAULT
    from the run it belongs to); on every VALID receipt the two are equal (join_ticks)."""
    value = (r.head.get("svticks") or "").strip()
    return int(value) if re.fullmatch(r"-?[0-9]{1,11}", value) else -2


def authority_hint(data):
    """Eligibility hint only; the existing reader still owns every codec/join. An anglecause journal with an angle
    operation that moved the view, or a predicted relative one (P2391: those land with post == pre, and their snap is
    accounted only with the REC's authority; predicted absolute sets are never accounted)."""
    lines = data.splitlines()
    begin = next((i for i, line in enumerate(lines) if line.strip() == b"begin"), None)
    if begin is None or b"anglecause 1" not in lines[:begin]:
        return False
    operations = (line.split() for line in lines[begin + 1:] if line.startswith(b"angleop "))
    return any(len(fields) in (15, 16) and (fields[8:11] != fields[11:14]   # P1865: a delta adds its packet
                                            or fields[7] == b"predicted" and fields[5] == b"qwdel2n")
               for fields in operations)


def join_journal_authority(r, rcptcheck, *, discover_rec=False):
    """Optional custody for an unbound source journal, not a receipt reread.

    Clone the verified receipt and captured sibling bytes. Auxiliary REC faults
    must neither replace historical receipt findings nor authorize an operation.
    Only the journal-owned content result returns to the delayed observation.
    """
    if r.ok is not True or r.faults or r.journal != "BLIND":
        return
    if not discover_rec and (not r.recpath or r.rec_report is not None):
        return  # full reads may reuse captured REC bytes, never rediscover them
    metrics = (r.journal_metrics or {}).get("metrics", {})
    if not metrics.get("identity_unresolved"):
        return
    data = r.file_bytes.get(os.path.splitext(r.path)[0] + ".hid")
    if not isinstance(data, bytes) or not authority_hint(data):
        return
    auxiliary = copy.deepcopy(r)
    try:
        if discover_rec:
            rcptcheck.join_rec(auxiliary)
        rcptcheck.join_ticks(auxiliary)
        if auxiliary.ioerror or auxiliary.faults or not auxiliary.recpath:
            return
        rec = rcptcheck.recording_report(auxiliary)
        if not rec.ok:
            return
        rcptcheck.join_journal(auxiliary)
        if auxiliary.ioerror or auxiliary.journal not in ("OK", "BLIND", "FAULT"):
            return
    except Exception:
        # Optional custody unavailable; retain the measured unbound journal.
        return
    r.journal = auxiliary.journal
    r.journal_detail = auxiliary.journal_detail
    r.journal_metrics = auxiliary.journal_metrics


ANGLES_CLEAR = False    # P1954: as rcptcheck's; nothing outside this file changes it, only tests set it
ANGLES_OFF = "clean angle results are off"


def stored_angles(angles, areason):
    """P1954: the angle word and reason that may be stored: FAULT, BLIND or none.  Any other word, from any reader or
    from an older row, is stored as BLIND."""
    if angles in ("", "BLIND", "FAULT") or (ANGLES_CLEAR and angles == "OK"):
        return angles, areason
    return "BLIND", ("%s; %s" % (ANGLES_OFF, areason))[:1000]


def late_journal_angles(r, rcptcheck):
    """P1872: a journal that arrives after the full read re-runs the angle join, which holds the view to it.  On a
    clone, as join_journal_authority does, and only against the recording of the finish the receipt signs (the
    P1867 join): what comes back is the anchor's word -- its own fault, OK, or BLIND -- never another rule's fault
    (those stay the full read's), except P2280's tick rule, which reads the journal's tk lines and so could not judge
    before it arrived.  receipt_step stores it unless the angles are FAULT (the late-view rule)."""
    value = rcptcheck.signed_get(r, "ticks") or ""
    ticks = int(value) if value.isascii() and value.isdigit() and len(value) <= 11 else 0
    if r.ok is not True or "hid" in r.digest_bad or r.journal in ("", "ABSENT", "PENDING") or ticks <= 0:
        return
    auxiliary = copy.deepcopy(r)
    try:
        rcptcheck.join_rec(auxiliary)
        if auxiliary.ioerror or not auxiliary.recpath or rcptcheck._end_ticks(auxiliary.recdata) != ticks:
            return
        rcptcheck.join_angles(auxiliary, {})
        if auxiliary.ioerror or not auxiliary.angles:
            return
    except Exception:
        return
    # The anchor's word as a key, not the combined fault line (which names it only when its fault comes first).
    own = getattr(auxiliary, "angle_anchor_fault", None) \
        if getattr(auxiliary, "angle_anchor", None) == "fault" else None
    own = own or getattr(auxiliary, "angle_tick_fault", None)     # P2280
    r.angles = "FAULT" if own else "OK" if auxiliary.angles == "OK" else "BLIND"
    r.angles_detail = auxiliary.angles_detail
    if own:
        r.fault(own)


def receipt_rec_runids(mapname):
    """Header-only readiness hints; actual receipt joins must re-observe bytes."""
    if surfd.clean_map(mapname) is None:
        return set()
    if TOOLS not in sys.path:
        sys.path.insert(0, TOOLS)
    try:
        import rcptcheck
    except ImportError:
        return set()

    found = set()
    for path in _rec_candidates(rcptcheck.GAME, mapname):
        if not os.path.isfile(path):
            continue
        try:
            runid = _rec_head_runid(path)
        except OSError:
            continue  # unknown availability cannot produce an evidence fault
        if runid:
            found.add(runid)
    return found


def receipt_step(conn, limit=200, now=None):
    """Read every receipt not read yet, store the verdict, bind the key.

    -> (read, faults).  A fault here is a fault in the EVIDENCE, not in this
    step; a fault in this step is printed and returns (0, 0).  `faults` counts
    the RECEIPT verdict only -- a journal-content fault is stored in its own
    column and does not move a badge (see rcptcheck.join_journal).
    """
    t0 = int(time.time()) if now is None else now
    try:
        conn.executescript(surfd.RECEIPTS_SQL)
        # A RECEIPT IS READ ONCE AND THE ROW OUTLIVES THE FILE, which is the
        # point: `run_evidence_days` reaps the .rcpt and the verdict stays.  It
        # also means this set only grows -- about 200 bytes a run, so a year of
        # the current fleet is tens of MB, and a GC for it would be a policy
        # about how long a verdict is worth keeping that nobody has asked for.
        #
        # Source arrival is not permission to reinterpret an entire receipt.
        # Only a captured interrupted initial full read gets automatic full
        # completion; its placeholder BLIND is not a measured angle finding.
        # Journals have explicit ABSENT/PENDING observations; a successful full
        # read captures a missing view in scheduling metadata. Unknown historical
        # readiness is not inferred from today's files. --reread-receipts remains
        # the explicit full-read/threshold decision, never an identity waiver.
        # P1873: a source a completed read checked is inspected again once its
        # stat and bytes change. The outcome is a host-integrity note, never a
        # receipt change. Reads before P1873 stored no print: not watched.
        rows = {r[0]: tuple(r[1:]) for r in
                conn.execute("SELECT runid, stale, journal, identity, pub, signed_at, map FROM receipts")}
        baselines = {r[0][len("receipt_baseline:"):] for r in conn.execute(
            "SELECT k FROM sweepmeta WHERE k GLOB 'receipt_baseline:*'")}
        legacy_pending = sum(not ident and (jr == "PENDING" or st in (1, 2))
                             and rid not in baselines
                             for rid, (st, jr, ident, _pub, _at, _map) in rows.items())
        if legacy_pending:
            print("receipt identity unknown: %d legacy pending reread(s) deferred"
                  % legacy_pending, file=sys.stderr)
        # THE SAME SETTLE WINDOW THE EVIDENCE INDEX USES, and for the same
        # reason one level along: the receipt is written at the run's end edge
        # and the upload it commits to arrives AFTERWARDS, so a receipt read the
        # instant it appears records "no .view on this host" for a file that is
        # on its way.  Ten minutes is far past the 25 s a two-minute sidecar
        # takes at 30 ms RTT.
        cutoff = t0 - surfd.EVIDENCE_SETTLE
        allow = server_allowlist()
        if allow[3]:
            print("sweep: receipt server check off: %s" % allow[3], file=sys.stderr)
        vkey = lambda f: "receipt_view_wait:" + os.path.relpath(f, surfd.EVIDENCE_DIR)
        view_wait = {r[0]: r[1] for r in conn.execute(
            "SELECT k, v FROM sweepmeta WHERE k GLOB 'receipt_view_wait:*'")}
        rkey = lambda f: "receipt_rec_wait:" + os.path.relpath(f, surfd.EVIDENCE_DIR)
        rec_wait = {r[0]: r[1] for r in conn.execute(
            "SELECT k, v FROM sweepmeta WHERE k GLOB 'receipt_rec_wait:*'")}
        rec_hints = {}
        prel = lambda f: os.path.relpath(f, surfd.EVIDENCE_DIR)
        prints = {}     # rel -> {src: [key, sha256, value]}; see keep_prints
        for k, v in conn.execute("SELECT k, v FROM sweepmeta WHERE k GLOB 'receipt_print:*'"):
            rel, digest, src = _parse_print(k)
            prints.setdefault(rel, {})[src] = [k, digest, v]
        tkey = lambda f: "receipt_turn:" + prel(f)
        turns = {r[0]: r[1] for r in conn.execute(
            "SELECT k, v FROM sweepmeta WHERE k GLOB 'receipt_turn:*'")}
        refresh = {}    # key -> print: a .rec header now naming another run (written below)
        srcpath = lambda f, src: src[4:] if src.startswith("rec:") else f[:-5] + "." + src

        def swapped(f):
            # Changed and settled (ctime: utime cannot set it). Absence is not
            # evidence: a pruned source keeps the last verdict. Cheap: a stat,
            # and a bounded header read for a .rec; hashing waits for the loop.
            out = []
            for src, entry in sorted(prints.get(prel(f), {}).items()):
                p = srcpath(f, src)
                try:
                    st = os.stat(p)
                    if (not stat.S_ISREG(st.st_mode) or stat_print(st) == entry[2]
                            or st.st_ctime > cutoff):
                        continue
                    if src.startswith("rec:"):
                        named = _rec_head_runid(p)
                        if named is not None and named != name(f):
                            entry[2] = refresh[entry[0]] = stat_print(st)
                            continue
                except OSError:
                    continue
                out.append(src)
            return out

        def set_print(f, src, digest, value):
            entry = prints[prel(f)][src]
            conn.execute("DELETE FROM sweepmeta WHERE k = ?", (entry[0],))
            entry[:] = [_print_key(prel(f), digest, src), digest, value]
            conn.execute("INSERT OR REPLACE INTO sweepmeta (k, v) VALUES (?, ?)", (entry[0], value))

        def write_note(f, src, runid, outcome, new_sha, new_print):
            # P1873's host-integrity note: latest per source, bounded, logged once.
            entry = prints[prel(f)][src]
            kind = src.split(":")[0]
            note = {"at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t0)), "source": kind,
                    "file": os.path.basename(srcpath(f, src))[:200], "outcome": outcome[:300],
                    "old": {"sha256": entry[1], "print": entry[2] if entry[2] > 0 else None},
                    "new": {"sha256": new_sha, "print": new_print}}
            conn.execute("INSERT OR REPLACE INTO sweepmeta (k, v) VALUES (?, ?)",
                         ("replaced:%s|%s" % (runid, kind), json.dumps(note, sort_keys=True, separators=(",", ":"))))
            print("sweep: %s: %s replaced after it was checked (server-side): %s"
                  % (runid, os.path.splitext(srcpath(f, src))[1], outcome[:300]), file=sys.stderr)

        def replace_failed(f, src, runid, why):
            # Bounded: after REPLACE_TRIES the change is noted as not inspected.
            entry = prints[prel(f)][src]
            tries = 1 - min(entry[2], 0)
            st = _stat(srcpath(f, src))
            with conn:
                if tries < REPLACE_TRIES or st is None:
                    set_print(f, src, entry[1], -tries)
                else:
                    write_note(f, src, runid, "replaced; not inspected after %d tries (%s)" % (tries, why),
                               None, stat_print(st))
                    set_print(f, src, entry[1], stat_print(st))

        def replacement_turn(f, runid, src):
            # P1873: inspect one replaced source. NEVER writes `receipts`: a later
            # finish can rewrite the .rec honestly (Patch 426 keeps the runid) and
            # the collector never replaces a .view/.hid, so this is host integrity,
            # kept as the latest note per source for admin. -> 1 when deferred.
            entry = prints[prel(f)][src]
            judged = entry[1]
            kind = src.split(":")[0]
            p = srcpath(f, src)
            hashed = _hash_print(p)
            if hashed is None or hashed[2] > cutoff:
                replace_failed(f, src, runid, "unreadable or changing")
                return 1
            noted = conn.execute("SELECT v FROM sweepmeta WHERE k = ?", ("replaced:%s|%s" % (runid, kind),)).fetchone()
            try:
                seen = json.loads(noted[0])["new"]["sha256"] if noted else None
            except (TypeError, ValueError, KeyError):
                seen = None
            if hashed[0] == seen or (hashed[0] == judged and not noted):
                # Bytes already noted, or the checked ones with nothing noted (a
                # touch, copy or KEEP link): only the stat moved.
                with conn:
                    set_print(f, src, judged, hashed[1])
                return 0
            if hashed[0] == judged:
                outcome = "the file matches the checked bytes again"
            elif kind == "rec":
                try:
                    with open(p, "rb") as fh:
                        data = fh.read()
                except OSError:
                    data = None
                if data is None or hashlib.sha256(data).hexdigest() != hashed[0]:
                    replace_failed(f, src, runid, "changed while inspected")
                    return 1
                ticks = conn.execute("SELECT ticks FROM receipts WHERE runid = ?", (runid,)).fetchone()
                outcome = _rec_outcome(p, data, runid, ticks[0] if ticks else -2)
                if outcome is None:     # another run's recording now: not this receipt's
                    with conn:
                        set_print(f, src, judged, hashed[1])
                    return 0
            else:
                prior = rows[runid]
                try:
                    got = read_receipt(f, journal_only=kind == "hid", view_only=kind == "view",
                                       defer_view=True, replaced=src,
                                       expected_identity=prior[2], expected_pub=prior[3])
                except ReceiptIdentityChanged as exc:
                    print("%s: %s" % (os.path.basename(f), exc), file=sys.stderr)
                    replace_failed(f, src, runid, "receipt identity changed")
                    return 1
                if (got is None or got[9]
                        or any(v[2] == 0 or v[3] > cutoff for v in got[16].values())):
                    replace_failed(f, src, runid, "unread, deferred, torn or unsettled")
                    return 1
                outcome = replaced_outcome(got, kind)
            with conn:
                write_note(f, src, runid, outcome, hashed[0], hashed[1])
                set_print(f, src, judged, hashed[1])
            return 0

        def rec_due(f):
            if rkey(f) not in rec_wait:
                return False
            mapname = rows[name(f)][5]
            if mapname not in rec_hints:
                rec_hints[mapname] = receipt_rec_runids(mapname)
            return name(f) in rec_hints[mapname]

        # glob hides unreadable map directories as well as an unreadable root.
        # Enumerate both levels explicitly: incomplete coverage must not move
        # the marker that lets admin distinguish unsigned from not read yet.
        files = []
        with os.scandir(surfd.EVIDENCE_DIR) as maps:
            for entry in maps:
                if entry.is_dir():
                    with os.scandir(entry.path) as evidence:
                        files.extend(f.path for f in evidence if f.name.endswith(".rcpt"))
        files.sort()
        # Base order: never-read oldest first, then stale/PENDING rereads.
        # Preserve queue identities across passes so failures and fresh arrivals
        # cannot monopolize the bounded attempt window. Coverage is separate from
        # ALL unread fresh files, not inferred from this processing order.
        name = lambda f: os.path.basename(f)[:-5]
        fresh = []
        stat_incomplete = False
        retry = 0
        for f in files:
            if name(f) not in rows:
                try:
                    fresh.append((os.path.getmtime(f), f))
                except OSError:
                    # Its age is unknown: no safe new coverage boundary.
                    stat_incomplete = True
                    retry += 1
                    fresh.append((None, f))  # retain identity even before the first stat
        fresh.sort(key=lambda item: (item[0] is None, item[0] or 0, item[1]))

        def journal_due(f):
            _st, journal, _identity, _pub, signed_at, _map = rows[name(f)]
            return journal in ("PENDING", "ABSENT") and (
                os.path.isfile(f[:-5] + ".hid")
                or (journal == "PENDING" and t0 - signed_at >= surfd.JOURNAL_WAIT))

        def due(f):
            stale, _journal, identity, _pub, _signed_at, _map = rows[name(f)]
            if not identity and name(f) not in baselines:
                return False    # migration's stale=1 is NOT operator permission
            if stale in (1, 2):
                return True
            # ABSENT is an observation, not a final verdict on a future upload.
            # Only a final .hid wakes an ABSENT row; only PENDING expires on the
            # ORIGINAL signing observation. Touching the path cannot reset it.
            try:
                if vkey(f) in view_wait and (os.path.isfile(f[:-5] + ".view")
                                             or os.path.isfile(f[:-5] + ".viewrefused")):   # P1704: late either way
                    return True
                if journal_due(f) or rec_due(f):
                    return True
            except OSError:
                return False
            if swapped(f):
                watched.add(f)      # due only for a replaced source: behind other work
                return True
            return False
        watched = set()
        todo = [(m, f, True) for m, f in fresh] + \
               [(None, f, False) for f in files if name(f) in rows and due(f)]
        # A queue position belongs to a path, not an index into a rebuilt list.
        # New items join the tail; an attempted item goes back to the tail.
        # sweepmeta holds scheduling and P1873's host-integrity notes -- never
        # receipt evidence or key sightings.
        qkey = lambda f: "receipt_retry:" + os.path.relpath(f, surfd.EVIDENCE_DIR)
        queued = {r[0]: r[1] for r in conn.execute(
            "SELECT k, v FROM sweepmeta WHERE k GLOB 'receipt_retry:*'")}
        active = {qkey(f) for _m, f, _fresh in todo}
        # A once-seen but unobserved receipt can disappear before recovery.
        # Forgetting it would later turn lost evidence into an unsigned run.
        lost = {k for k in queued if k not in active
                and name(k[len("receipt_retry:"):]) not in rows}
        if lost:
            stat_incomplete = True
            listed_keys = {qkey(f) for f in files}
            retry += sum(k not in listed_keys for k in lost)
        sequence = max(queued.values(), default=0)
        with conn:
            # Listing completed before here; incomplete enumeration never reaps
            # an observed-missing source. A journal/view alone cannot revive it.
            listed_views = {vkey(f) for f in files}
            conn.executemany("DELETE FROM sweepmeta WHERE k = ?",
                             [(k,) for k in view_wait if k not in listed_views])
            listed_recs = {rkey(f) for f in files}
            conn.executemany("DELETE FROM sweepmeta WHERE k = ?",
                             [(k,) for k in rec_wait if k not in listed_recs])
            conn.executemany("DELETE FROM sweepmeta WHERE k = ?",
                             [(k,) for k in queued if k not in active and k not in lost])
            listed_rels = {prel(f) for f in files}
            conn.executemany("DELETE FROM sweepmeta WHERE k = ?",
                             [(entry[0],) for rel, srcs in prints.items()
                              if rel not in listed_rels for entry in srcs.values()])
            conn.executemany("UPDATE sweepmeta SET v = ? WHERE k = ?",
                             [(v, k) for k, v in refresh.items()])
            due_turns = {tkey(f) for _m, f, _fresh in todo}
            conn.executemany("DELETE FROM sweepmeta WHERE k = ?",
                             [(k,) for k in turns if k not in due_turns])
            for _mtime, path, _is_fresh in todo:
                key = qkey(path)
                if key not in queued:
                    sequence += 1
                    queued[key] = sequence
                    conn.execute("INSERT INTO sweepmeta (k, v) VALUES (?, ?)", (key, sequence))
        todo.sort(key=lambda item: (item[1] in watched, queued[qkey(item[1])]))
        # Behind other work, but at least one a pass: failing work ahead cannot starve them.
        first = next((i for i, item in enumerate(todo) if item[1] in watched), None)
        if first is not None and 0 < limit <= first:
            todo.insert(limit - 1, todo.pop(first))
        unread = {f: m for m, f in fresh if m is not None and m <= cutoff}
        n = bad = jfault = attempts = 0
        for mtime, path, is_fresh in todo:
            if attempts >= limit:
                break
            runid = name(path)
            if mtime is None:
                try:
                    mtime = os.path.getmtime(path)
                except OSError:
                    attempts += 1
                    sequence += 1
                    with conn:
                        conn.execute("UPDATE sweepmeta SET v = ? WHERE k = ?",
                                     (sequence, qkey(path)))
                    retry += 1
                    continue
            if mtime > cutoff:
                continue
            delayed = not is_fresh and rows[runid][0] not in (1, 2)
            view_ready = delayed and vkey(path) in view_wait and (os.path.isfile(path[:-5] + ".view")
                                                                  or os.path.isfile(path[:-5] + ".viewrefused"))
            journal_ready = delayed and journal_due(path)
            rec_ready = delayed and rec_due(path)
            # P1873: arrivals (as one turn) and each replaced source take turns,
            # so an unreadable one cannot hold the rest back. An arrival keeps
            # its own semantics for its source.
            ready = {"view": view_ready, "hid": journal_ready}
            turn_of = ((["arrival"] if view_ready or journal_ready or rec_ready else []) +
                       [s for s in (swapped(path) if delayed else []) if not ready.get(s, rec_ready)])
            turn = turns.get(tkey(path), 0)
            replacing = turn_of[turn % len(turn_of)] if turn_of else "arrival"
            replacing = None if replacing == "arrival" else replacing
            if replacing:
                view_ready = journal_ready = rec_ready = False
            # Alternate co-ready sources, not just rows. An unreadable view must
            # not monopolize its own receipt's ready HID (and vice versa).
            view_only = view_ready and (not journal_ready or view_wait[vkey(path)] != 2)
            # Alternate a pending recording with other sources; the existing
            # view/HID alternation then gives every co-ready source a turn.
            rec_only = rec_ready and (not (view_ready or journal_ready) or rec_wait[rkey(path)] != 2)
            view_only = view_only and not rec_only
            journal_only = delayed and journal_ready and not (view_only or rec_only)
            if replacing:
                rec_only, view_only, journal_only = (replacing.startswith("rec:"), replacing == "view",
                                                     replacing == "hid")
            attempts += 1
            sequence += 1
            with conn:
                conn.execute("UPDATE sweepmeta SET v = ? WHERE k = ?", (sequence, qkey(path)))
                if len(turn_of) > 1:
                    conn.execute("INSERT OR REPLACE INTO sweepmeta (k, v) VALUES (?, ?)", (tkey(path), turn + 1))
                elif tkey(path) in turns:
                    conn.execute("DELETE FROM sweepmeta WHERE k = ?", (tkey(path),))
                if rec_ready and (view_ready or journal_ready):
                    conn.execute("UPDATE sweepmeta SET v = ? WHERE k = ?",
                                 (2 if rec_only else 1, rkey(path)))
                if view_ready and journal_ready and not rec_only:
                    conn.execute("UPDATE sweepmeta SET v = ? WHERE k = ?",
                                 (2 if view_only else 1, vkey(path)))
            if delayed and not (view_only or journal_only or rec_only):
                # Eligibility can disappear after queueing. Consume/rotate this
                # bounded attempt, but never fall through to an unrelated source
                # (or a full reread) and erase its completed historical finding.
                retry += 1
                continue
            if replacing:
                retry += replacement_turn(path, runid, replacing)
                continue
            prior = rows.get(runid)
            partial_key = "receipt_partial:" + os.path.relpath(path, surfd.EVIDENCE_DIR)
            partial_state = conn.execute("SELECT v FROM sweepmeta WHERE k = ?",
                                         (partial_key,)).fetchone() if prior else None
            # Value 2 belongs only to an interrupted INITIAL observation, not
            # old operator-partial rows or a guess from today's source files.
            automatic_partial = bool(prior and prior[0] in (1, 2) and
                                     partial_state and partial_state[0] == 2)
            try:
                got = read_receipt(path, journal_only=journal_only, view_only=view_only,
                                   rec_only=rec_only,
                                   defer_view=vkey(path) in view_wait or rkey(path) in rec_wait,
                                   expected_identity=prior[2] if prior else None,
                                   expected_pub=prior[3] if prior else None,
                                   server_allow=allow[:3], accounts=conn)
            except ReceiptIdentityChanged as exc:
                print("%s: %s" % (os.path.basename(path), exc), file=sys.stderr)
                retry += 1
                continue
            # A failed read or a file gone since listing measured no evidence.
            # Leave it retryable, and never claim coverage past an unread run.
            if got is None or not os.path.exists(path):
                retry += 1
                continue
            verdict, pub, mapname, angles, reason, sig, journal, jreason, owed = got[:9]
            partial, identity = got[9:11]
            angles, areason = stored_angles(angles, got[13])
            jmetrics = got[14]
            rticks = got[15] if len(got) > 15 else -2
            sources = got[16] if len(got) > 16 else {}
            signed_at = prior[4] if prior else max(1, int(mtime))
            if view_only or rec_only:
                old = conn.execute("SELECT verdict FROM receipts WHERE runid = ?", (runid,)).fetchone()
                fault = verdict == "FAULT" and old is not None and old[0] != "FAULT"
                with conn:
                    if fault:
                        conn.execute("UPDATE receipts SET verdict = 'FAULT', reason = ?"
                                     " WHERE runid = ?", (reason, runid))
                    # Earlier angle faults are historical evidence; absence or a
                    # later clean/BLIND pair cannot clear them. No journal update.
                    if angles:
                        conn.execute("UPDATE receipts SET angles = ?, angles_reason = ?"
                                     " WHERE runid = ? AND angles != 'FAULT'", (angles, areason, runid))
                    if not partial:
                        conn.execute("DELETE FROM sweepmeta WHERE k = ?", (qkey(path),))
                        keep_prints(conn, prel(path), sources)
                        if view_only or (rec_only and not got[11]):
                            conn.execute("DELETE FROM sweepmeta WHERE k = ?", (vkey(path),))
                        if got[12]:
                            # A late view may retain an observed-missing rec,
                            # never rearm a completed/unknown recording source.
                            if rkey(path) in rec_wait:
                                conn.execute("INSERT OR REPLACE INTO sweepmeta (k, v) VALUES (?, 1)", (rkey(path),))
                        else:
                            conn.execute("DELETE FROM sweepmeta WHERE k = ?", (rkey(path),))
                n += 1
                bad += fault
                retry += partial
                continue
            if partial and not is_fresh:
                # A stale FULL reread measured a new fault but not the content
                # joins. Preserve their prior evidence and the stale retry flag.
                old = conn.execute("SELECT verdict FROM receipts WHERE runid = ?",
                                   (runid,)).fetchone()
                with conn:
                    if not automatic_partial:
                        conn.execute("UPDATE receipts SET verdict = 'FAULT', reason = ?, at = ?,"
                                     " sig = CASE WHEN pub = ? THEN ? ELSE sig END,"
                                     " identity = CASE WHEN identity = '' THEN ? ELSE identity END"
                                     " WHERE runid = ?", (reason, t0, pub, sig, identity, runid))
                    conn.execute("INSERT OR REPLACE INTO sweepmeta (k, v) VALUES (?, ?)",
                                 (partial_key, 2 if automatic_partial else 1))
                    if journal == "FAULT":  # a digest mismatch WAS measured
                        conn.execute("UPDATE receipts SET journal = ?, journal_reason = ?, journal_metrics = ?"
                                     " WHERE runid = ?" +
                                     (" AND journal != 'FAULT'" if automatic_partial else ""),
                                     (journal, jreason, jmetrics, runid))
                n += 1
                bad += old is not None and old[0] != "FAULT"
                retry += 1
                continue
            if journal_only:
                # Due to a pending or post-timeout journal. The journal columns
                # move, and the verdict only TOWARD FAULT: a late .hid or .view
                # that does not hash to what was signed is a fault the first read
                # could not see, while a .rec pruned since must not clear one
                # (reviews of 692503c and 9c672d1).
                if journal == "ABSENT" and owed and t0 - signed_at < surfd.JOURNAL_WAIT:
                    continue
                old = conn.execute("SELECT verdict FROM receipts WHERE runid = ?",
                                   (runid,)).fetchone()
                fault = verdict == "FAULT" and old is not None and old[0] != "FAULT"
                with conn:
                    if fault:
                        conn.execute("UPDATE receipts SET verdict = 'FAULT', reason = ?"
                                     " WHERE runid = ?", (reason, runid))
                    conn.execute("UPDATE receipts SET journal = ?, journal_reason = ?, journal_metrics = ?"
                                 " WHERE runid = ?", (journal, jreason, jmetrics, runid))
                    if angles:      # P1872: the late journal re-anchors the angles, never clearing a FAULT
                        conn.execute("UPDATE receipts SET angles = ?, angles_reason = ?"
                                     " WHERE runid = ? AND angles != 'FAULT'", (angles, areason, runid))
                    conn.execute("DELETE FROM sweepmeta WHERE k = ?", (qkey(path),))
                    keep_prints(conn, prel(path), sources)
                n += 1
                bad += fault
                jfault += journal == "FAULT"
                continue
            # A signed journal that is not here yet may still be uploading, one
            # chunk per round trip: PENDING, read again when it arrives, ABSENT
            # once JOURNAL_WAIT after signing has passed without it.
            if journal == "ABSENT" and owed and t0 - signed_at < surfd.JOURNAL_WAIT:
                journal = "PENDING"
                jreason = "the receipt signs a journal that has not arrived yet"
            observed_at = t0
            recovering = conn.execute("SELECT v FROM sweepmeta WHERE k = ?", (partial_key,)).fetchone()
            if recovering:
                # This is completion of a partial reread, not a new operator
                # decision to reinterpret the old evidence. Missing sources
                # must not erase faults measured before the I/O interruption.
                old = conn.execute("SELECT verdict, reason, angles, journal, journal_reason, angles_reason, journal_metrics, at, sig"
                                   " FROM receipts WHERE runid = ?", (runid,)).fetchone()
                if old:
                    if old[0] == "FAULT":
                        verdict, reason = old[0], old[1]
                    if old[2] == "FAULT" or (not angles and not automatic_partial):
                        angles, areason = old[2], old[5]
                    if old[3] == "FAULT" or (old[3] == "OK" and journal in ("ABSENT", "PENDING", "BLIND")):
                        journal, jreason, jmetrics = old[3], old[4], old[6]
                    if automatic_partial:
                        observed_at, sig = old[7], old[8]
            angles, areason = stored_angles(angles, areason)    # after the older row's word above
            # First signed_at is the file's mtime: the lobby writes it at the
            # run's end. Preserve that observation across known rereads; a
            # retimed copy is not a later signature. Resume runids start earlier.
            with conn:
                conn.execute(
                    "INSERT OR REPLACE INTO receipts"
                    " (runid, map, pub, verdict, angles, reason, at, sig, signed_at, stale,"
                    "  journal, journal_reason, identity, angles_reason, journal_metrics, ticks)"
                    " VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    (runid, mapname, pub, verdict, angles, reason, observed_at, sig,
                     signed_at, 2 if partial else 0, journal, jreason,
                     prior[2] if prior and prior[2] else identity, areason, jmetrics, rticks))
                if not automatic_partial:
                    bind_key(conn, runid, pub, t0)
                if partial:
                    # Keep the rotated queue slot and capture the unfinished
                    # full observation; no new readiness or historical recheck.
                    conn.execute("INSERT OR REPLACE INTO sweepmeta (k, v) VALUES (?, 2)", (partial_key,))
                else:
                    conn.execute("DELETE FROM sweepmeta WHERE k = ?", (qkey(path),))
                    conn.execute("DELETE FROM sweepmeta WHERE k = ?", (partial_key,))
                    keep_prints(conn, prel(path), sources)
                conn.execute("DELETE FROM sweepmeta WHERE k = ?", ("receipt_baseline:" + runid,))
                # Readiness is established only by a complete captured full read,
                # never by a partial fault, a stat, or a journal-only observation.
                if not partial:
                    if got[11]:
                        conn.execute("INSERT OR REPLACE INTO sweepmeta (k, v) VALUES (?, 1)", (vkey(path),))
                    else:
                        conn.execute("DELETE FROM sweepmeta WHERE k = ?", (vkey(path),))
                    if got[12]:
                        conn.execute("INSERT OR REPLACE INTO sweepmeta (k, v) VALUES (?, 1)", (rkey(path),))
                    else:
                        conn.execute("DELETE FROM sweepmeta WHERE k = ?", (rkey(path),))
            unread.pop(path, None)
            n += 1
            bad += verdict != "VALID" and not automatic_partial
            retry += partial
            jfault += journal == "FAULT"
        # A PENDING row whose receipt was reaped is never read again, and its
        # journal went with it: ABSENT once the wait is over.
        listed = set(name(f) for f in files)
        gone = [rid for rid, (_st, jr, ident, _pub, _at, _map) in rows.items()
                if ident and jr == "PENDING" and rid not in listed]
        if gone:
            with conn:
                conn.executemany(
                    "UPDATE receipts SET journal = 'ABSENT', journal_reason = ?"
                    " WHERE runid = ? AND journal = 'PENDING' AND signed_at < ?",
                    [("the journal never arrived", rid, t0 - surfd.JOURNAL_WAIT)
                     for rid in gone])
        # THE WATERMARK covers only the fully observed prefix, regardless of
        # rotation, budget, or failures. Unknown ages prevent any new boundary.
        through = min([cutoff] + [int(m) - 1 for m in unread.values()])
        with conn:
            if not stat_incomplete:
                conn.execute("INSERT OR REPLACE INTO sweepmeta (k, v)"
                             " VALUES ('receipts_through', ?)", (through,))
        if retry:
            print("sweep: %d receipt read(s) deferred after I/O or identity loss; "
                  "coverage %s" % (retry, "unchanged (unknown file age)"
                                  if stat_incomplete else "bounded before unread receipts"),
                  file=sys.stderr)
        if jfault:
            # SAID, because the column it lands in is not on any board and
            # nothing else would mention it.  A journal that does not hold up is
            # the finding the whole input-evidence chain exists to produce, and
            # this is the only place in the cron path that would ever see one.
            print("sweep: %d receipt(s) have a journal beside them that does not "
                  "hold up (receipts.journal = FAULT)" % jfault, file=sys.stderr)
        return n, bad
    except Exception as exc:
        print("sweep: receipt step failed: %r" % exc, file=sys.stderr)
        return 0, 0


def mark_receipts_stale(conn):
    """--reread-receipts.  MARKED, NOT DELETED: the rows stay until each is
    read again (200 a pass), so admin never judges first keys from a partial
    table, and a row whose .rcpt is gone keeps its last verdict.  `pubkeys`
    is untouched -- re-reading the same files must not count a run twice."""
    with conn:
        conn.executescript(surfd.RECEIPTS_SQL)
        surfd.receipts_v8(conn)
        # A new explicit decision retires only automatic initial-completion
        # authority. Existing mode-1 operator reads remain in flight as before.
        conn.execute("DELETE FROM sweepmeta WHERE k GLOB 'receipt_partial:*' AND v = 2")
        # Separate explicit baseline permission from migration's stale=1.
        # This establishes CURRENT metadata only; it cannot recover history.
        conn.execute("INSERT OR REPLACE INTO sweepmeta (k, v)"
                     " SELECT 'receipt_baseline:' || runid, 1 FROM receipts WHERE identity = ''")
        # 2, not receipts_v8's 1: the row's sig is KNOWN, so admin keeps
        # judging on it until the re-read replaces it.  A row already at 1
        # stays there -- its sig is still unknown.
        return conn.execute("UPDATE receipts SET stale = 2 WHERE stale = 0").rowcount


def bind_key(conn, runid, pub, t0):
    """Trust on first use, and NOTHING ELSE.

    The row is a (key, player) PAIR.  A key that signs for two players and a
    player who signs with two keys both become two rows, which is the whole
    point: `fskey` is a local file nobody backs up, so a reinstall legitimately
    makes a second key, and a shared machine legitimately makes a second player.
    A schema that stored "the" key per player would answer both questions by
    throwing away what was needed to ask them.

    `first_at`/`last_at` are when this pair was OBSERVED by this job, not when
    the runs were made -- a re-read moves `last_at`.  The run's own time is in
    `receipts.at` and on the board row.
    """
    if not pub:
        return
    row = conn.execute("SELECT player FROM replays WHERE runid = ?"
                       " AND kind IN ('run', 'evidence') AND player <> ''"
                       " ORDER BY kind = 'evidence' LIMIT 1", (runid,)).fetchone()
    if not row:
        return          # nothing on a board names this run; there is no player yet
    player = row[0]
    conn.execute("INSERT OR IGNORE INTO pubkeys (pub, player, first_at, last_at, runs)"
                 " VALUES (?, ?, ?, ?, 0)", (pub, player, t0, t0))
    # `runs` IS RECOUNTED AND NEVER INCREMENTED, which is not a style choice:
    # the first cut did `runs = runs + 1` and --reread-receipts then counted
    # every run a second time -- the test's own control caught it saying 2 where
    # the comment beside the flag claimed 1.  A counter that is bumped by an
    # EVENT is wrong whenever the event can repeat; the quantity wanted is how
    # many distinct runs this pair has, and `receipts` already holds them.
    # It also self-heals: a run whose board row arrived after its receipt was
    # read is counted by the next run the same pair makes.
    conn.execute(
        """UPDATE pubkeys SET last_at = ?, runs = (
               SELECT COUNT(DISTINCT rc.runid) FROM receipts rc
                WHERE rc.pub = pubkeys.pub AND EXISTS (
                      SELECT 1 FROM replays rp WHERE rp.runid = rc.runid
                        AND rp.kind IN ('run', 'evidence')
                        AND rp.player = pubkeys.player))
            WHERE pub = ? AND player = ?""", (t0, pub, player))


def evidence_step(conn):
    """surfd schema 6's upkeep: index and GC the evidence behind stage rows.
    A fault is reported and never stops the verification.
    -> (rows indexed, rows dropped)."""
    try:
        added = surfd.index_evidence(conn)["indexed"]
        surfd.requeue_evidence(conn)
        surfd.restage_rejected(conn)
        return added, surfd.gc_evidence(conn)
    except Exception as exc:
        print("sweep: evidence step failed: %r" % exc, file=sys.stderr)
        return 0, 0


def similarity_step(conn, limit=50, max_pairs=200, max_seconds=10.0,
                    max_sql_steps=1000000, max_lock_ms=1000, hard_process=False):
    """surfd schema 10: store the cross-run similarity sample.  STORE-ONLY --
    nothing here moves a badge or a verdict, and a fault is printed rather than
    raised, because a measurement that cannot run must not take the checks that DO
    gate badges down with it.  -> (pairs stored, notable, note)."""
    for name, value in (("limit", limit), ("max_pairs", max_pairs)):
        if type(value) is not int or not 0 <= value <= 9223372036854775807:
            raise ValueError("%s must be an integer in 0..9223372036854775807" % name)
    if not math.isfinite(max_seconds):
        raise ValueError("max_seconds must be finite")
    if type(max_sql_steps) is not int or max_sql_steps < 0:
        raise ValueError("max_sql_steps must be a nonnegative integer")
    if type(max_lock_ms) is not int or not 0 <= max_lock_ms <= 2147483647:
        raise ValueError("max_lock_ms must be an integer in 0..2147483647")
    if type(hard_process) is not bool:
        raise ValueError("hard_process must be a boolean")
    if limit <= 0 or max_pairs <= 0 or max_seconds <= 0 or max_sql_steps == 0:
        return 0, 0, ""
    if conn.in_transaction:
        return 0, 0, "sims unavailable: active caller transaction (coverage not measured)"
    mod = _simcheck()
    if mod is None:
        return 0, 0, "sims unavailable: collector support could not load (coverage not measured)"
    try:
        if hard_process:
            return mod.process_step(conn, surfd, os.path.abspath(__file__),
                                    tools_dir=TOOLS, limit=limit, max_pairs=max_pairs,
                                    max_seconds=max_seconds, max_sql_steps=max_sql_steps,
                                    max_lock_ms=max_lock_ms)
        # Sweep owns the otherwise unused progress and busy-handler slots.
        # Restore the caller's numeric busy timeout before badge-gating work.
        with mod.lock_wait(conn, max_lock_ms):
            reads = mod.ReadBudget(conn, max_sql_steps)
            return mod.similarity_step(conn, surfd, limit=limit, tools_dir=TOOLS,
                                       max_pairs=max_pairs, max_seconds=max_seconds,
                                       read_budget=reads)
    except Exception as exc:
        print("sweep: similarity step failed: %r" % exc, file=sys.stderr)
        return 0, 0, "sims unavailable: collection failed (coverage not measured)"


def _simcheck():
    """The simcheck module, or None with the reason already printed.

    Imported lazily and cached, exactly as the receipt step imports its checkers
    inside the function: a host without simcheck.py must keep running the
    verification it has run since Patch 349.  The cache keeps the failure to one
    line per process; each cron tick is a new process, so a broken host prints it
    every tick, as a failing receipt step does.
    """
    global _SIMCHECK
    if _SIMCHECK is not None:
        return _SIMCHECK[0]
    try:
        import simcheck
        _SIMCHECK = (simcheck, "")
    except Exception as exc:
        print("sweep: similarity step unavailable: %r" % exc, file=sys.stderr)
        _SIMCHECK = (None, repr(exc))
    return _SIMCHECK[0]


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[1])
    ap.add_argument("--limit", type=int, default=20)
    ap.add_argument("--dry-run", action="store_true",
                    help="list what would be verified or indexed and exit")
    ap.add_argument("--reread-receipts", action="store_true",
                    help="forget every stored receipt verdict so the next pass "
                         "reads them again (after a checker change)")
    ap.add_argument("--sims", type=int, default=50,
                    help="how many runs to compare per pass (store-only, "
                         "schema 10; 0 disables the step)")
    ap.add_argument("--sims-pairs", type=int, default=200,
                    help="maximum new similarity pair attempts per pass (default 200; "
                         "0 disables; not a timeout or coverage guarantee)")
    ap.add_argument("--sims-seconds", type=float, default=10.0,
                    help="cooperative similarity admission seconds (default 10; 0 disables); "
                         "in-flight work finishes, not a hard timeout")
    # P1878: one full source rotation measured 3.08M steps on live 28 Nov (16,362 pairs, 219 batches); 4M holds it
    # in one pass (3.125M used, 0.34 s) until stored pairs grow ~28%, then it spreads over passes again.
    ap.add_argument("--sims-sql-steps", type=int, default=4000000,
                    help="selected similarity SQL read instruction allowance (default 4000000; "
                         "0 disables collection); not time, write or RSS bound")
    ap.add_argument("--sims-lock-ms", type=int, default=1000,
                    help="similarity SQLite wait per lock operation (default 1000 ms; "
                         "0 means no wait); not a pass deadline; normal sweep wait restored")
    args = ap.parse_args(argv)
    if not 0 <= args.sims_lock_ms <= 2147483647:
        ap.error("--sims-lock-ms must be in 0..2147483647")
    if args.sims_sql_steps < 0:
        ap.error("--sims-sql-steps must be nonnegative")
    if not 0 <= args.sims <= 9223372036854775807:
        ap.error("--sims must be nonnegative and at most 9223372036854775807")
    if not 0 <= args.sims_pairs <= 9223372036854775807:
        ap.error("--sims-pairs must be nonnegative and at most 9223372036854775807")
    if not math.isfinite(args.sims_seconds) or args.sims_seconds < 0:
        ap.error("--sims-seconds must be finite and nonnegative")
    conn = surfd.connect()
    try:
        return _main_connected(conn, args)
    finally:
        conn.close()


def _main_connected(conn, args):
    """Run the existing steps; main owns lifetime, each step owns its commits."""
    ensure_schema(conn)
    if args.dry_run:
        for row in pending(conn, args.limit):
            print(row["id"], row["map_dir"], relpath(row))
        print("evidence:", surfd.index_evidence(conn, dry_run=True))
        done = {row[0] for row in conn.execute(
            "SELECT runid FROM receipts WHERE stale = 0")} \
            if conn.execute("SELECT name FROM sqlite_master WHERE type='table'"
                            " AND name='receipts'").fetchone() else set()
        todo = [p for p in sorted(glob.glob(os.path.join(surfd.EVIDENCE_DIR,
                                                         "*", "*.rcpt")))
                if os.path.basename(p)[:-5] not in done]
        print("receipts: %d unread" % len(todo))
        through = conn.execute("SELECT v FROM sweepmeta WHERE k = 'receipts_through'")\
            .fetchone() if conn.execute("SELECT name FROM sqlite_master WHERE type='table'"
                                        " AND name='sweepmeta'").fetchone() else None
        print("receipts read through: %s" % (time.strftime("%Y-%m-%dT%H:%M:%S",
              time.localtime(through[0])) if through else "never"))
        try:
            import simcheck
            # Only this diagnostic subsection is non-initializing; main's general
            # schema/import setup is unchanged. Missing history is not empty history.
            if args.sims_sql_steps:
                try:
                    reads = simcheck.ReadBudget(conn, args.sims_sql_steps)
                    exists = reads.rows("SELECT 1 FROM sqlite_master WHERE type='table' AND name='sims'")
                    if exists:
                        cap = 10 ** 6
                        n = simcheck.pending_count(conn, cap, read_budget=reads)
                        print("sims pending: %s%d run(s) with unobserved eligible pairs"
                              % ("at least " if n == cap else "", n))
                    else:
                        print("sims pending: unavailable (table missing)")
                except simcheck.ReadLimit:
                    print("sims pending: unavailable (SQL read limit; coverage not measured)")
            else:
                print("sims pending: unavailable (SQL reads disabled)")
            if args.sims_sql_steps:
                # P1859: same-leg run pairs whose only rows are older readers' skips, which the installed reader
                # re-measures.  A manual diagnostic: ten times the pass allowance (0.9M steps at live size, 28 Nov).
                try:
                    rs, why = simcheck._recsim(TOOLS)
                except Exception as exc:
                    rs, why = None, repr(exc)
                if rs is None:
                    print("sims re-measure backlog: unavailable (reader: %s)" % why)
                elif simcheck.reader_revision(rs) <= 1:
                    print("sims re-measure backlog: none (installed reader revision 1)")
                else:
                    rev = simcheck.reader_revision(rs)
                    try:
                        k, why = simcheck.stale_count(conn, rev, 10 ** 6,
                                                      read_budget=simcheck.ReadBudget(conn, 10 * args.sims_sql_steps))
                        print("sims re-measure backlog: unavailable (%s)" % why if k is None else
                              "sims re-measure backlog: %s%d pair(s) whose only rows are unmodelled/malformed/no-rows "
                              "skips older readers made and this one has not tried (reader revision %d)" % ("at least " if k == 10 ** 6 else "", k, rev))
                    except simcheck.ReadLimit:
                        print("sims re-measure backlog: unavailable (SQL read limit)")
            # Summary gets an independent allowance; pending exhaustion is not
            # evidence that the stored sample is empty or itself unavailable.
            line = (simcheck.summary_line(conn,
                    read_budget=simcheck.ReadBudget(conn, args.sims_sql_steps))
                    if args.sims_sql_steps else "sims: unavailable (SQL reads disabled)")
            print(line or "sims: no pairs stored yet")
        except Exception as exc:
            print("sims: unavailable (%r)" % exc)
        return 0
    if args.reread_receipts:
        n = mark_receipts_stale(conn)
        print("sweep: marked %d receipt verdict(s) to read again" % n)
    added, dropped = evidence_step(conn)
    rcpts, rbad = receipt_step(conn)
    sims, simnotable, simnote = similarity_step(conn, limit=args.sims,
                                               max_pairs=args.sims_pairs,
                                               max_seconds=args.sims_seconds,
                                               max_sql_steps=args.sims_sql_steps,
                                               max_lock_ms=args.sims_lock_ms,
                                               hard_process=True)
    counts = sweep(conn, args.limit)
    line = " ".join("%s %d" % kv for kv in sorted(counts.items())) or "nothing to verify"
    if added or dropped:
        line += " evidence +%d -%d" % (added, dropped)
    if simnote:
        line += " " + simnote
    if simnotable:
        # PRINTED WHEN IT IS NOT ZERO, for the receipt step's reason: this is the
        # one line in this step worth a human reading.  It is NOT an accusation --
        # nothing was demoted and nothing will be -- but a pair at or over 0.95 is
        # worth opening, and the sweep log is where somebody looks.
        line += " (%d SIMILAR PAIR(S) OVER %.2f -- store-only, no badge moved)" % (
            simnotable, (_simcheck() or _NoNotable).NOTABLE)
    if rcpts:
        line += " receipts %d" % rcpts
        # PRINTED WHEN IT IS NOT ZERO, not only under a flag: a receipt that
        # does not check out is the one line in this job worth a human reading,
        # and the sweep log is where somebody looks.
        if rbad:
            line += " (%d WITH FAULTS)" % rbad
    stamp = time.strftime("%Y-%m-%dT%H:%M:%S")
    note = disk_note()
    if note:
        print("%s sweep: %s" % (stamp, note))     # before the sweep line, which stays last
    print("%s sweep: %s" % (stamp, line))
    return 0


def disk_note():
    """Patch 423: one line while the data drive is low, '' otherwise.  A check
    that cannot read the drive says so rather than staying quiet."""
    try:
        d = surfd.disk_status()
    except Exception as exc:
        return "disk check failed: %r" % exc
    if not d["warn"]:
        return ""
    return ("DISK LOW %.1f GB free of %.1f GB (%.0f%% used) on %s, warns under %.1f GB"
            % (d["free"] / 2 ** 30, d["total"] / 2 ** 30, d["used_pct"], d["path"],
               d["floor"] / 2 ** 30))


if __name__ == "__main__":
    if sys.argv[1:] == ["--similarity-worker"]:
        module = _simcheck()
        sys.exit(module.process_worker(surfd, similarity_step) if module is not None else 2)
    sys.exit(main())
