#!/usr/bin/env python3
"""prederr_triage.py -- read prederror reports (Patch 1195) and say where each one started.

A report is what a lobby stores in data/prederr/<map>/<utc>_<slot>.txt: the lobby's header, the
client's context (== context) and the engine's comparison ring (== ring), or the client's own
pair data/prederr/<stem>.txt + <stem>_ctx.txt.  For each report this prints the worst prederr,
the first ring row before it where the client and server disagree by more than --eps units, the
rows around that, and the context lines (server prints, mirror triggers, gates, warp ops) from
--window seconds before it to after the worst.

Comparison rows are selective, not a packet/ACK journal. The bounded == server section records
command-part observations, sampled at the next PlayerPreThink. Missing rows do not prove lost
packets or commands that never executed. Piece durations are input time, not measured simulation
time. Native v1 command fields may also have the pre-P1326 identity defect; provenance is shown
before interpreting them. Native v2 adds event-time prediction provenance without regrading v1.

Each report also gets the player's view (visible correction from the engine's `# 1` re-blend lines,
time to agreement and repeated snaps from the ring, all at the 8-unit detail threshold) and a class
with its reason (prederr_report.CLASSES; `unknown` when the evidence does not decide).

Usage:
    python tools/prederr_triage.py REPORT [REPORT ...]
    python tools/prederr_triage.py --fetch DIR      # copy the lobbies' data/prederr/ here, then read it
    python tools/prederr_triage.py --health DIR [--client-dir DIR2]
        # corpus health: stored -> has ring -> validated -> paired -> replay-qualified, with reason
        # codes, class counts, counters totals and an ALERT for complete reports without their ring.
        # Aggregates only: no file names, players or accounts.

For a local snapshot without an error popup, run `prederr_dump boomer_check.txt`
in the game console, then read ftesurf/data/prederr/boomer_check.txt with this tool.
That captures retained comparisons locally; it does not upload a report.
No above-epsilon difference describes only those rows, not earlier/future errors.
"""
import argparse
import collections
import contextlib
import io
import math
import re
import subprocess
import sys
from pathlib import Path

PI = "proto@192.168.1.102"
PI_DIR = "/srv/nvme/ftesurf-server/game/ftesurf/data/prederr/"
PI_RD_DIR = "/srv/nvme/ftesurf-ops/reportd-state/prederr/"     # P1554: reportd's <stem>.client halves

# Also support -I and file-based test imports, where tools/ is not on sys.path.
if str(Path(__file__).resolve().parent) not in sys.path:
    sys.path.insert(0, str(Path(__file__).resolve().parent))
import prederr_report as reports
import prederr_replay as replay
from prederr_report import RING_COLS, RING_V2_COLS, SV_COLS, err


def clean(s):
    """A report is client-written: no terminal control bytes reach the screen."""
    s = re.sub(r"(?<![0-9a-f])[0-9a-f]{32}(?![0-9a-f])", "[redacted]", s)
    return "".join(c if c == "\t" or 32 <= ord(c) < 127 or ord(c) > 159 else "?" for c in s)


def parse(text):
    r = reports.parse(text)
    return r.head, r.ctx, r.rows, r.sv


def load(path):
    r = reports.load(path)
    return r.head, r.ctx, r.rows, r.sv


def provenance(head, ctx, binding):
    """Allowlist diagnostics, never echo the lobby's account/address headers."""
    for prefix in ("FTESURF-PREDRING", "# engine ", "# command_identity ", "unsupported ring schema"):
        line = next((s for s in head if s.startswith(prefix)), None)
        if line:
            print("  " + clean(line))
    for prefix in ("reporter ", "capture ", "filters ", "counters "):   # P2455 binding and filter load, P2462 counters
        line = next((s for s in ctx if s.startswith(prefix)), None)
        if line:
            print("  " + clean(line))
    if binding:
        print("  command identity: declared acknowledged move/local seat, sequence-tag checked (not attestation)")
    else:
        engine = next((s for s in head if s.startswith("# engine ")), "")
        patch = re.search(r"patch-(\d{1,10})", engine)
        label = "pre-P1326 command identity not qualified" if patch and int(patch.group(1)) < 1326 else "command identity not qualified by this dump"
        print("  WARNING: " + label + "; timing/angles/movement/buttons may belong to another command")
    return binding


def gap_report(rows, wi):
    """Describe gaps between retained comparisons, not unobserved packet history."""
    if wi == 0:
        print("  first row of the ring: no row before it to compare")
        return None
    dts = sorted(rows[i]["t"] - rows[i - 1]["t"] for i in range(1, len(rows)))
    med = dts[len(dts) // 2] if dts else 0
    prev, w = rows[wi - 1], rows[wi]
    gap = w["t"] - prev["t"]
    if gap < max(0.08, 3 * med):
        return None
    dp = math.dist((prev["sx"], prev["sy"], prev["sz"]), (w["px"], w["py"], w["pz"]))
    ds = math.dist((prev["sx"], prev["sy"], prev["sz"]), (w["sx"], w["sy"], w["sz"]))
    print("  COMPARISON GAP: %.3f s between retained samples (usual %.3f s); no comparisons for seq %d..%d" % (
        gap, med, prev["seq"] + 1, w["seq"] - 1))
    print("       packet receipt/ACK history unknown; sampled endpoint displacements: predicted %.0f, authoritative %.0f units" % (dp, ds))
    return prev


def server_report(sv, srows, worst, prev):
    """Observed command identities and delayed body samples in a frozen window."""
    if not sv:
        print("  server section absent; command receipt/execution unknown")
        return
    if sv[0].startswith("== server none"):
        print("  server rows: " + clean(sv[0][len("== server "):]))
        return
    for line in sv[1:]:
        if line.startswith("packet stalls"):
            print("  server counters (not window-local): " + clean(line))
        elif line.startswith("mark "):
            print("  server: " + clean(line))
    if not srows:
        print("  server rows: none in the section")
        return
    tagged = [r for r in srows if r["kind"]]
    if tagged:
        print("  captured SV tagged bounds: %d..%d; %d total rows" % (
            min(r["seq"] for r in tagged), max(r["seq"] for r in tagged), len(srows)))
    print("  SV body/mode sampled at next PreThink; inter-command transitions can change them")
    lo = max(prev["seq"] if prev else worst["seq"] - 4, worst["seq"] - 2000)
    hi = worst["seq"] + 2
    span = [r for r in srows if (r["kind"] and lo <= r["seq"] <= hi)]
    fills = [r for r in srows if not r["kind"]]
    wt = next((r["t"] for r in srows if r["kind"] and r["seq"] == worst["seq"]), None)
    if wt is not None:
        near_fill = [r for r in fills if abs(r["t"] - wt) < 1.0]
        for line in sv[1:]:
            f = line.split()
            try:
                near = line.startswith("stall ") and len(f) >= 3 and abs(float(f[1]) - wt) < 2.0
            except ValueError:
                near = False
            if near:
                print("  SERVER STALL near it: " + clean(line))
        if near_fill:
            print("  KIND 0: %d untagged observations within 1 s; loss-fill/special input cannot be distinguished here" % len(near_fill))
    ran = {r["seq"] for r in span}
    missing = [s for s in range(int(lo) + 1, int(worst["seq"]) + 1) if s not in ran]
    msec = sum(r["piece"] for r in span if lo < r["seq"] <= worst["seq"])   # one row per piece
    n = int(worst["seq"] - lo)
    print("  observed tagged identities %d/%d in seq %d..%d: %.1f ms logged input-piece duration" % (
        len([s for s in ran if lo < s <= worst["seq"]]), n, lo + 1, worst["seq"], msec))
    print("  predicted/authoritative simulated duration unknown without event-time tick/carry evidence")
    if missing:
        show = missing if len(missing) <= 12 else missing[:6] + ["..."] + missing[-4:]
        print("  no matching tagged SV row captured: " + " ".join(str(s) for s in show))
        print("  absence is not proof of nonexecution: bounded capture/untagged paths may omit identities")
    print("  server rows (t realtime kind seq msec piece offset origin velocity movetype ground impulse):")
    for r in span:
        print("    %9.3f %9.3f k%d %6d %5.1f %5.1f %5.1f  %9.1f %9.1f %9.1f  %7.1f %7.1f %7.1f  mt%d g%d i%d" % (
            r["t"], r["rt"], r["kind"], r["seq"], r["msec"], r["piece"], r["off"], r["ox"], r["oy"], r["oz"],
            r["vx"], r["vy"], r["vz"], r["movetype"], r["onground"], r["impulse"]))


def print_comparison(r, mark, binding):
    inputs = "inputs" if binding and r.get("cmdvalid") == 1 else "inputs(unqualified)"
    print("   %s seq %5d err %8.2f  pred %9.1f %9.1f %9.1f  srv %9.1f %9.1f %9.1f  pvz %7.1f "
          "gnd %d/%d pm %d  %s move %d %d %d btn %d" % (
              mark, r["seq"], err(r), r["px"], r["py"], r["pz"], r["sx"], r["sy"], r["sz"], r["pvz"],
              r["pground"], r["sground"], r["pmtype"], inputs, r["fwd"], r["side"], r["up"], r["buttons"]))
    if r.get("predvalid") == 1:
        print("       saved prediction: pm %d, seed seq %d carry %.6f ms, phase hit %d, parts %d ticks %d" % (
            r["predpm"], r["seedseq"], r["seedcarry"] * 1000, r["phasehit"], r["parts"], r["ticks"]))
        if r["predpm"] != r["pmtype"]:
            print("       movement-mode boundary observed; not automatically expected or excused")


def player_view(report):
    """What the player saw, or why it is unknown (prederr_report.measures)."""
    m = reports.measures(report)
    if m['start'] is None:
        print("  player view: unknown (%s)" % m['visible_why'])
        return
    print("  player view from seq %d (disagreement = %g+ units, the engine's detail threshold):" % (m['start'], reports.AGREE))
    vis = []
    if m['visible_mark'] is not None:
        vis.append("%.1f units at the mark" % m['visible_mark'])
    else:
        vis.append("unknown at the mark (%s)" % m['visible_why'])
    if m['visible_peak']:
        vis.append("largest %.1f at seq %d" % m['visible_peak'])
    if m['visible_unknown']:
        vis.append("%d later detail(s) without a re-blend" % m['visible_unknown'])
    print("    visible correction: " + "; ".join(vis))
    if m['agree']:
        print("    agreement after %d commands, %.0f ms (%d comparison(s) at/above it)" % m['agree'])
    elif m['agree_censored']:
        print("    no agreement before the ring ends (>= %d commands, >= %.0f ms, %d comparisons)" % m['agree_censored'])
    else:
        print("    agreement: unknown (%s)" % m['agree_why'])
    if m['episodes'] is not None:
        print("    snaps: %d separate episode(s) in %d comparisons over %.0f ms%s" % (
            m['episodes'], m['window'][0], m['window'][1], " -- repeated" if m['episodes'] > 1 else ""))


def print_class(report):
    c = reports.classify(report)
    where = "mark" if c['at'] is not None and c['at'] == c['mark'][0] else "peak"
    print("  class: %s%s: %s" % (c['cls'], "" if c['at'] is None else " (%s seq %d)" % (where, c['at']), clean(c['reason'])))
    other = c['peak'] if where == "mark" else c['mark']
    if other[0] is not None and other[0] != c['at']:
        print("    %s seq %d: %s: %s" % ("peak" if where == "mark" else "mark", other[0], other[1], clean(other[2])))
    return c


def upload_verdict(path):
    return _delivery(reports.load(path))


def _delivery(report):
    return {'inline': 'client half whole (inline)', 'http': 'client half by http',
            'missing': 'client half sent by http, but no matched .client file beside this one',
            'incomplete': 'no completion marker; client half not confirmed',
            'abandoned': 'client half abandoned, not whole',
            'refused': 'client half refused, not whole'}.get(report.delivery)


def triage(path, eps, window, around):
    report = reports.load(path)
    head, ctx, rows, sv = report.head, report.ctx, report.rows, report.sv
    print("=" * 78)
    print(clean(str(path)))
    for line in head:
        if line.startswith(("utc ", "map ", "client ")):
            print("  " + clean(line))
    verdict = _delivery(report)
    if verdict:
        print("  upload: " + verdict)
    if report.issues:
        print("  integrity/coverage: " + ", ".join(report.issues))
    if report.mark_seq is not None:
        print("  first mark (lobby): seq %d" % report.mark_seq)
    if report.peak_seq is not None:
        print("  reported peak: seq %d, %.2f units" % (report.peak_seq, report.peak))
    # P1552: this player's earlier uploads, from the client's notes (cl_prederr.qc PE_Note "upload ...")
    for line in [l for l in ctx if re.search(r"^\S+ \S+ upload\b", l)][-6:]:
        print("  earlier upload note: " + clean(line))
    binding = provenance(head, ctx, report.binding)
    if report.soft_issues:
        print("  optional diagnostics not read: " + ", ".join(report.soft_issues))
    player_view(report)
    print_class(report)
    if not rows:
        print("  no valid ring rows for the declared schema; report not graded")
        return False
    print("  ring: %d rows, seq %d..%d, %.1f s" % (len(rows), rows[0]["seq"], rows[-1]["seq"],
                                                   rows[-1]["t"] - rows[0]["t"]))
    worst = report.ring_worst
    if report.peak_seq is not None:
        print("  retained ring maximum: seq %d, %.2f units" % (worst["seq"], err(worst)))
    if err(worst) <= eps:
        print("  no disagreement above eps %.3g in retained ring (largest %.3f units)" % (eps, err(worst)))
        print("  diagnostic snapshot only; errors outside these retained position comparisons are unknown")
        print("  last retained comparisons:")
        for r in (rows[-around:] if around > 0 else []):
            print_comparison(r, " ", binding)
        return True
    # The line the report was made for (header "client <stem> worst N seq S"), not an excused one
    # elsewhere in the ring (P1238).
    named = [r for r in rows if r["seq"] == report.peak_seq]
    if report.peak_seq is not None:
        if len(named) == 1 and err(named[0]) > eps:
            worst = named[0]
        elif len(named) != 1:
            print("  reported peak missing or ambiguous; showing retained ring maximum instead")
    wi = rows.index(worst)
    first = wi
    while first > 0 and err(rows[first - 1]) > eps:
        first -= 1
    print("  worst: seq %d off by %.1f (predicted %.1f %.1f %.1f, server %.1f %.1f %.1f)" % (
        worst["seq"], err(worst), worst["px"], worst["py"], worst["pz"], worst["sx"], worst["sy"], worst["sz"]))
    print("  disagreement starts at seq %d (%d retained comparisons before the worst, eps %.1f)" % (
        rows[first]["seq"], wi - first, eps))
    prev = gap_report(rows, wi)
    server_report(sv, report.server_rows, worst, prev if prev is not None else (rows[wi - 1] if wi else None))
    print("  rows around the start:")
    for r in rows[max(0, first - around):min(len(rows), wi + around + 1)]:
        mark = "*" if r is worst else (">" if r is rows[first] else " ")
        print_comparison(r, mark, binding)
    lo, hi = rows[first]["seq"] - window * 70, worst["seq"] + 20
    print("  context (seq %d..%d):" % (lo, hi))
    for line in ctx:
        m = re.match(r"([\d.]+) (\d{1,10}) (.*)", line)
        if m and lo <= int(m.group(2)) <= hi:
            print("    " + clean(line))
    return True


# replay.plan's CANNOT TELL texts, as reason codes
_PLAN_CODES = (("no ring or no worst", "no-ring-or-peak"), ("peak absent", "peak-not-in-ring"),
               ("no lead-in", "no-lead-in"), ("no ring row for the state", "no-start-state"),
               ("more commands than", "too-many-commands"), ("no valid inputs", "no-valid-inputs"),
               ("no ring rows from", "no-rows"))
COUNTER_KEYS = "over skipped marks dumps local valid invalid stored failed cancelled".split()   # P2462 order
_STEM = re.compile(r"(.+)_(\d{8}_\d{6})_p(\d{1,5})_s(\d{1,3})")                    # sv_prederr.qc file name


def _replay_reasons(report):
    """Why prederr_replay would not grade this report (empty = qualified); runs no rig."""
    rep = replay.parse_report(report)
    try:
        with contextlib.redirect_stdout(io.StringIO()):
            rows = replay.plan(rep, argparse.Namespace(start=None, before=60, after=60, ping=None))[3]
    except SystemExit as e:
        return [next((code for key, code in _PLAN_CODES if key in str(e)), "plan-refused")]
    return replay.coverage(rep, rows)


def _top(counter, n=8):
    return ", ".join("%s %d" % kv for kv in sorted(counter.items(), key=lambda kv: (-kv[1], kv[0]))[:n]) or "none"


def _session_totals(runs):
    """counters are per-map running totals at each capture: sum the last report of each run of
    non-decreasing counters on one map/port/slot (and session, where the client printed one), not every
    report (which would count a session twice)."""
    total, sessions = collections.Counter(), 0
    for seq in runs.values():
        cur = None
        for _, c in sorted(seq, key=lambda x: x[0]):
            if cur is not None and not all(c.get(k, 0) >= v for k, v in cur.items()):
                total.update(cur)
                sessions += 1
            cur = c
        total.update(cur)
        sessions += 1
    return total, sessions


def health(lobby_dir, client_dir=None):
    """The corpus funnel: stored > has ring > validated (no integrity issue) > replay-qualified, with
    paired = the validated that came by HTTP. Reason codes say who fell out at each step."""
    paths = sorted(p for p in Path(lobby_dir).glob("*.txt") if not p.name.endswith("_ctx.txt"))
    n = collections.Counter()
    out = {k: collections.Counter() for k in ("delivery", "ring", "valid", "replay")}
    classes, bymap, view = collections.Counter(), collections.defaultdict(collections.Counter), collections.Counter()
    agree_ms, ringless, with_ring, runs = [], [], [], collections.defaultdict(list)
    for p in paths:
        try:
            report = reports.load(p, client_dir)
        except (OSError, ValueError):
            n["unreadable"] += 1
            continue
        if report.delivery in ("legacy", "local"):
            n["not a lobby report"] += 1
            continue
        n["stored"] += 1
        utc = next((s[4:23] for s in report.head if s.startswith("utc ")), "?")
        out["delivery"][report.delivery] += 1
        c = reports.classify(report)
        classes[c["cls"]] += 1
        bymap[c["cls"]][report.map or "?"] += 1
        m = reports.measures(report)
        view["visible known"] += m["visible_mark"] is not None
        view["agreement known"] += m["agree"] is not None or m["agree_censored"] is not None
        view["never agreed in the ring"] += m["agree_censored"] is not None
        view["repeated snaps"] += (m["episodes"] or 0) > 1
        if m["agree"]:
            agree_ms.append(m["agree"][1])
        if report.counters is not None:
            n["with counters"] += 1
            k = _STEM.fullmatch(p.stem)
            c = dict(report.counters)
            sid = c.pop("session", None)        # random per map: two players on one slot stay apart
            runs[((k[1], k[3], k[4]) if k else (p.stem,)) + (sid,)].append((k[2] if k else utc, c))
        # automated: the lobby froze its rows for the client's capture mark; complete: whole client half
        complete = report.delivery in ("inline", "http") and report.mark_seq is not None
        if complete and "missing-ring" in report.issues:
            ringless.append(utc)
        elif complete and report.rows:
            with_ring.append(utc)
        if not report.rows:
            out["ring"][report.issues[0] if report.issues else "no-rows"] += 1
            continue
        n["has ring"] += 1
        if report.issues:
            out["valid"].update(report.issues)
            continue
        n["validated"] += 1
        n["paired"] += report.delivery == "http"
        reasons = _replay_reasons(report)
        if reasons:
            out["replay"].update(reasons)
            continue
        n["replay-qualified"] += 1
    print("prediction report health: %d lobby file(s)%s" % (n["stored"], " + client halves from " + clean(str(client_dir)) if client_dir else ""))
    if n["unreadable"] or n["not a lobby report"]:
        print("  skipped: %d unreadable, %d not lobby reports" % (n["unreadable"], n["not a lobby report"]))
    print("  stored            %5d   client half: %s" % (n["stored"], _top(out["delivery"])))
    print("  has ring          %5d   without: %s" % (n["has ring"], _top(out["ring"])))
    print("  validated         %5d   ring but integrity issue: %s" % (n["validated"], _top(out["valid"])))
    print("  paired (HTTP)     %5d   of the validated; %d inline need no pairing" % (n["paired"], n["validated"] - n["paired"]))
    print("  replay-qualified  %5d   not: %s" % (n["replay-qualified"], _top(out["replay"])))
    if ringless:
        print("ALERT: %d complete automated report(s) without their ring (utc %s .. %s); last complete one with a ring: %s" % (
            len(ringless), min(ringless), max(ringless), max(with_ring) if with_ring else "none"))
    print("classes (the mark's, else the peak's): " + ", ".join("%s %d" % (k, classes[k]) for k in reports.CLASSES if classes[k]))
    for k in reports.CLASSES[:-1]:
        if classes[k]:
            print("  %-17s %s" % (k, _top(bymap[k], 6)))
    agree_ms.sort()
    print("player view: visible correction known %d, agreement known %d (median %s ms), never agreed in the ring %d, repeated snaps %d" % (
        view["visible known"], view["agreement known"], "%.0f" % agree_ms[len(agree_ms) // 2] if agree_ms else "-",
        view["never agreed in the ring"], view["repeated snaps"]))
    if n["with counters"]:
        total, sessions = _session_totals(runs)
        keys = [k for k in COUNTER_KEYS if k in total] + sorted(k for k in total if k not in COUNTER_KEYS)
        print("counters (%d report(s), %d map session(s)): %s" % (
            n["with counters"], sessions, " ".join("%s %g" % (k, total[k]) for k in keys)))
    else:
        print("counters: no report carries a counters line (clients before P2462)")
    return n


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("reports", nargs="*")
    ap.add_argument("--fetch", metavar="DIR", help="scp the lobbies' data/prederr/ into DIR first")
    ap.add_argument("--eps", type=float, default=1.0, help="units of disagreement that count (default 1)")
    ap.add_argument("--window", type=float, default=2.0, help="context seconds before the start")
    ap.add_argument("--around", type=int, default=4, help="ring rows shown around the start")
    ap.add_argument("--health", metavar="DIR", help="corpus health summary over DIR's lobby files")
    ap.add_argument("--client-dir", metavar="DIR", help="with --health: reportd's .client halves, if not beside them")
    a = ap.parse_args()
    if a.health:
        if a.reports or a.fetch:
            ap.error("--health reads a directory; no reports or --fetch with it")
        return 0 if health(a.health, a.client_dir)["stored"] else 1
    paths = list(a.reports)
    failed = False
    if a.fetch:
        out = Path(a.fetch)
        out.mkdir(parents=True, exist_ok=True)
        # P1554: reportd's client halves (<stem>.client) come from its own prederr dir into the same folder.
        for src in (PI_DIR, PI_RD_DIR):
            r = subprocess.run(["scp", "-o", "BatchMode=yes", "-r", PI + ":" + src, str(out)],
                               capture_output=True, text=True)
            if r.returncode:
                failed = True
                print(r.stderr.strip() or "scp failed", file=sys.stderr)
        got = out / Path(PI_DIR.rstrip("/")).name    # scp -r puts the folder itself under DIR
        paths += sorted(str(p) for p in got.rglob("*.txt") if not p.name.endswith("_ctx.txt"))
    if not paths:
        ap.error("no reports")
    for p in paths:
        try:
            if triage(p, a.eps, a.window, a.around) is False:
                failed = True
        except (OSError, ValueError) as e:
            failed = True
            print("%s: not read (%s)" % (p, e))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
