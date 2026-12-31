#!/usr/bin/env python3
"""
hidcheck.py -- read a raw input journal and say whether it is well formed.

WHY THIS EXISTS, and it is the same argument reccheck.py makes for the .rec.  The
.hid has one writer (IN_Journal_* in engine/client/in_generic.c) and no reader in
the game at all, so nothing has ever disagreed with it.  This is written from the
FORMAT COMMENT above IN_Commands rather than from that code, so a writer which
drifts from its own documentation is caught rather than matched.

WHAT A .hid IS FOR, because it decides what is worth checking.  It is an
anti-cheat artifact, not a playback one: the .rec already holds the authoritative
positions and the .view already holds angles at render rate.  What the journal
adds is the individual mouse reports BEFORE in_generic.c sums them per frame --
so the things worth validating are the ones a forgery would have to get right:
that the time base is self-consistent from two independent counters, that nothing
was silently lost, and that the file agrees with the .view sitting next to it.

WHAT IT CHECKS

  * magic, version, header keys, begin/end;
  * that every dt is a non-negative integer of microseconds;
  * THE TIME BASE, which is the load-bearing one: every line carries a dt and
    only 'f' lines carry an absolute, so the running sum of dt must arrive at
    each f's abs.  Those are written from two separate counters in the engine,
    so a disagreement means one of them is wrong;
  * that the trailer's event/frame/drop/hidden counts match what is actually in
    the file, for the same reason;
  * '!' drop markers and 'truncated', reported rather than faulted -- a journal
    that says it lost events is doing its job; one that lost them silently would
    be the bug, and that is exactly what cannot be detected from outside;
  * 'synth 1', which makes a file INADMISSIBLE as evidence and is reported that
    way rather than quietly;
  * 'rawinput 0', which means the mouse column is per-frame OS-summed deltas
    rather than per-report ones, so no timing conclusion may be drawn from it;
  * Patch 468's 'p' records and the two trailer fields they sum to:
    handle-less reports ACCEPTED as precision-touchpad input and the digitizer
    reports that armed the window; the accepted total must cover every pointer
    event on the touchpad's devid, and a `touchpad` device must be in the table;
  * Patch 2289's 'dev+'/'dev-' (a device arriving or leaving mid-journal: a
    re-plug, a USB KVM switch), 'dev!' (such changes the engine dropped) and
    'po' (touchpad reports refused: while the touchpad is off, or their motion
    while a mouse that has moved is present), all dt 0 and all
    reported, never judged -- except a device time past the closing trailer,
    which the writer cannot produce;
  * Patch 2289's 'src' (input taken that no enumerated device reported: keys,
    clicks and wheel another program sent, raw reports with no device handle,
    touch screen messages, with the sources seen), dt 0, reported, never judged.

And, when the .view sidecar is beside it, that the two describe the same run:
that the .view's `hid` key agrees that a journal was taken, that the movesequence
ranges overlap, and -- reported as a measurement, not asserted to be zero -- the
start gap, which is the two-video-frame cost of localcmd's deferral.

THE ANGLE/DELTA CHECK IS NOW IMPLEMENTED -- see check_identity() -- but read what
it is before relying on it.  Engine Patch 293 added a per-frame 'v' record
carrying the frame's raw counts AND the viewangles they produced, which is what
made it possible: the old plan of inverting sensitivity against the 'm' column
could not work, because IN_MoveMouse consumes the deltas summed rather than
per-report and the '.view' sidecar cannot be aligned to this file at all (the 'f'
marker is emitted only on a non-empty drain, so frames here are a SUBSET of
rendered frames).

WHAT IT DELIBERATELY DOES NOT CHECK, and this is the important sentence in this
docstring.  It does NOT establish that a human produced the counts, and it is not
attestation.  Both sides of the identity are computed by the engine from the
engine's own mx, so it tests the engine's multiplication.  Anything that alters
the counts UPSTREAM of the capture -- _GRID (in_win.c:296, one static pointer
holding GetRawInputData), the event ring, or IN_MoveMouse itself, which is the
FTE analogue of the CInput::ApplyMouse that the known sample cheat detours --
produces a conforming record for free.  A replayed or synthesised input stream
satisfies it perfectly.

What a PASS means: the angle came from the counts as recorded.  Nothing more.
What a FAIL means: it did not, and that is arithmetic rather than suspicion.

Usage:
    python hidcheck.py                        # every .hid in data/runs
    python hidcheck.py <file> [<file> ...]
    python hidcheck.py --verbose
"""

import argparse
import array
import bisect
import glob
import io
import math
import os
import struct
import sys

SURFDIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RUNS = os.path.join(SURFDIR, "ftesurf", "data", "runs")

# Header keys the version is allowed to write.  Unknown keys are SKIPPED by a
# reader rather than rejected, so an unexpected one is a note and not a fault --
# the same additive rule the .rec and .view headers follow.
HEAD_V1 = {"map", "base", "rawinput", "rawkbd", "synth", "anglecause"}

# Engine Patch 293 appended the scale terms so the 'v' record's identity can be
# checked against a KNOWN constant rather than merely against itself.  They are
# additive, so a pre-293 file simply has none of them and the identity check is
# skipped rather than failed.
HEAD_P293 = {"sensitivity", "sensitivityscale", "m_yaw", "m_pitch", "m_filter",
             "m_accel", "m_accel_style", "m_accel_power", "m_accel_offset",
             "m_accel_senscap"}

# Engine Patch 301 appended device bindings beside the request: `rawinput`/`rawkbd`
# are the requested cvars; `rawmice`/`rawkbds` count devices INS_RawInput_Init
# enumerated and bound into its tables. In particular, rawkbds does not prove
# Windows accepted a keyboard registration. Additive: pre-301 files lack these
# counts, so checks needing them are skipped rather than assuming a grant.
HEAD_P301 = {"rawmice", "rawkbds"}

# Engine Patch 303 appended the device table:
#   dev <type> <devid|unset|-> "<name>"
# repeated, one line per enumerated device, between the scale terms and `begin`,
# and repeated again as `devmap` immediately before the trailer.
#
# THIS IS THE ONLY REPEATING HEADER KEY, so it does not go in `head` -- a dict
# would keep the last line and silently discard every other device, which for a
# two-mouse machine is precisely the evidence the patch exists to record.
#
# THE TWO TABLES ARE NOT REDUNDANT.  Devids are allocated lazily at first use, so
# `dev` is written before most devices have one and answers "what hardware was
# PRESENT at the start"; `devmap` is written at the end and answers "which device
# owns which devid".  A device in one and not the other was plugged or unplugged
# mid-run.
#
# `-` means the device cannot carry a devid at all (the "system" pseudo-devices);
# `unset` means it can but never produced an event.  NEITHER IS 0, and 0 is a
# real devid owned by a real device -- reading either as 0 would attribute one
# device's motion to another, which is the exact error this table exists to
# prevent.
HEAD_P303 = {"dev"}
# Patch 307: the injected-click block -- the request, and what it actually got.
HEAD_P307 = {"nolegacy", "nolegacylive"}
# Patch 468: precision touchpad digitizer collections bound at raw-input init.
HEAD_P468 = {"rawpads"}
# Patch 1424: 1 = legacy keys are checked against an observe-only raw keyboard.
HEAD_P1424 = {"kbdobserve"}
# Patch 1577: how many modules came from outside the game's and Windows' folders as the journal
# began (-1: the engine could not list them), each named on a repeating `module <class> <file>`
# line; untimestamped `module+` lines beside devmap name those loaded later. A note, never a fault.
HEAD_P1577 = {"modules"}
MODULE_CLASSES = ("program", "user", "other")
# Patch 1586: hooks below the journal. Header `hookscan 1` promises, beside module+ in the written journal,
# the distinct findings of every scan a worker thread made while the journal was open (0.5-2.5 s in, then
# every 10-20 s), most telling first, then the skips and the summary; all one block, dropped whole if it
# would not fit under the cap:
#   hook <kind> <site> <class> <owner> <hops>      at most HOOK_LINES
#   hookskip <what> <why>                           why: unreadable, malformed, stale (the file is not the
#                                                   one loaded: an update awaiting a restart, Wine), noheader,
#                                                   emulated (x64 on ARM64: system DLLs rewritten as loaded),
#                                                   imports (that module's import table could not be read),
#                                                   exports (its export directory is not readable, so slots
#                                                   importing from it were not checked)
#   hooks <found> <codebytes> <funcs> <slots> <execregions> <execkib> <debugger> <scans> <unread> <unlisted> <inflight>
# kind: wndproc, ptr, dll (a listed DLL loaded from outside the Windows folder), iat, eat, code (exe+rva/len),
# api (dll!export[+off]), draw (SwapBuffers: overlays), noread (a place that could not be read, counted in
# unread, not found). class/owner: where the patch leads -- a module's class (windows = under the Windows
# folder) and file, image (unlisted), unbacked, bad, int3, or -. The distinct findings over the scans number
# at least found; -1 with scans 0: no scan finished (inflight 1: one was under way as the journal ended). codebytes..unlisted except found/dbg/scans/unread are the
# last scan's; codebytes -1: the exe was not compared. debugger: 1 a debugger flag, 2 armed hardware
# breakpoints, 4 some thread's debug registers could not be read. Fields may be appended. Notes, never faults.
HOOK_KINDS = ("wndproc", "ptr", "dll", "iat", "eat", "code", "api", "draw", "noread")
HOOK_CLASSES = ("game", "windows", "program", "user", "other", "image", "unbacked", "bad", "int3", "-")
HOOK_LINES = 16
HEAD_P1586 = {"hookscan"}
# Patch 1594: header `keytiming 1` promises one untimestamped line before `end`, while the keyboard is observed:
#   keytimes <8 press buckets> <8 release buckets> <releases alone> [<presses legacy-first> <releases
#            legacy-first> <raw presses alone>]
# how far apart a real keyboard's raw report of the same scancode and each legacy press / release arrived --
# 0-0.5, 0.5-1, 1-2, 2-5, 5-10, 10-20, 20-50, 50-100 ms -- legacy releases no raw release met within 100 ms,
# matched pairs whose legacy message came first, and raw presses no legacy press met. The 8+8+1 layout is fixed;
# fields are appended. Covers the whole journal only with kbdobserve 1 and no 'o' (as P1424's 'y'). Notes, never
# faults; real-keyboard gaps are being calibrated.
KEYTIME_BINS = ("0-0.5", "0.5-1", "1-2", "2-5", "5-10", "10-20", "20-50", "50-100")
HEAD_P1594 = {"keytiming"}
# Engine Patch 2390: header `kturn 1` promises
#   kt <dt 0> <end> <ft> <keys> [<rot> [<n>]]   directly before every 'v' whose kpitch or kyaw is nonzero: the end
#       of the frame CL_AdjustAngles turned over on the journal's clock (frames tile: end - ft is the previous frame's
#       end), its frame time ('-': exactly the step from the last 'kt' end), the turn buttons' state bits as
#       CL_KeyState read them (KT_SLOT_* x 3 bits, KT_SPEED/STRAFE/KLOOK), the `rotate` command's share of kyaw (0
#       when absent) and how many such calls the 'v' folds (1 when absent). Engine Patch 2520: in slow practice
#       (TF_PRACTICE, STAT_FS_TIMESCALE below 1) <ft> is the frame time times the timescale, so a held key's
#       frames do not tile and read as unmeasured, never as wrong;
#   kb <dt 0> <held> <key>   the turn buttons held changed (KB_* bits), with the scancode the command carried (-1:
#       typed or an alias; -2: the state at the open, the first 'kb').
# KTurnCheck recomputes the keyboard term from them and the input table's turn speeds.
HEAD_P2390 = {"kturn"}

# Engine Patch 3041: a Linux PC, native or under Wine, hands over one merged pointer, so the `dev` table cannot name the
# mouse. `kmice <bus>:<vendor>:<product>[,...]` lists the models plugged in when the journal began, `none`, or `?` when the
# kernel's list could not be read. It does not say which one moved. A Windows PC writes no such line.
HEAD_P3041 = {"kmice"}

# Engine Patch 310 appended the render-integrity table:
#   render <cvar> "<value>" "<default>"
# repeated, one line per cvar, beside the device table and before `begin`.
#
# REPEATING, SO IT IS NOT A HEADER KEY -- a key/value header is a dict to every
# reader that parses one, and a dict keeps the LAST of a repeated key, so eleven
# cvars would arrive as one. The `dev` table learned this first.
#
# THE DEFAULT IS ON THE LINE WITH THE VALUE on purpose. A reader that knows only
# the value needs its own table of what is normal; that table drifts from the
# engine's, and the check silently starts measuring the wrong thing. With both
# here, "differs from default" is answerable with no model in the reader at all.
HEAD_P310 = {"render"}

# Engine Patch 312 added the matching `input` table -- the cvars that change what
# the counts BECOME rather than what the player could see -- and with it the 'd'
# record. Its presence is how this reader tells a journal that CAN answer the
# counts join from one that predates the question: a pre-312 file has no 'd', so
# a legitimate transform in it is indistinguishable from a mutated delta, and the
# join must be reported as unanswerable rather than as a break. Absent is not
# zero, for the sixth time.
HEAD_P312 = {"input"}

# Names that are not physical devices: FTE's own fallback paths, enumerated
# alongside the real hardware.  Excluded when counting mice against `rawmice`.
# Patch 387 adds the Linux backends' own (X11 core, DGA, one Wayland seat).
WINDOWS_PSEUDO = {"system", "di", "di7",
                  "nohandle"}   # Patch 2289: `keyboard N "nohandle"`, raw keyboard reports with no device handle
PSEUDO_DEVICES = WINDOWS_PSEUDO | {"x11", "dga", "wayland"}
# Patch 387: an X11 XTEST slave, listed but never counted as hardware.
# Patch 2289: `synthetic "nohandle"`, Windows raw reports with no device handle
# that were taken, likewise (listed once it has a devid).
PSEUDO_TYPES = {"xtest", "synthetic"}
# These classes route m/a records into the pointer array. Keyboard and joy IDs
# are allocated independently, even when the numbers happen to be equal.
POINTER_TYPES = {"mouse", "touchpad", "tablet", "xtest", "synthetic"}
# Patch 387: only a Linux backend enumerates `keyboard - "x11"|"wayland"`.
NONWIN_KEYBOARDS = {"x11", "wayland"}
# K_MOUSE1-5, K_MWHEELDOWN/UP, K_MOUSE6-10 (engine client/keys.h).
MOUSE_KEYS = set(range(178, 185)) | set(range(265, 270))
# K_MOUSE1..5: the buttons raw input reports flags for and the ones Patch 468's
# release rule covers.  Wheel keys and K_MOUSE6+ are mouse keys but not presses
# a release can be held against.
PAD_BUTTONS = set(range(178, 183))


def _cvar_tokens(rest, *, require_pair=False):
    """Decode COM_QuotedString's default plain or backslash-prefixed form.

    Only the prefixed form interprets escapes; plain backslashes are literal.
    Native legacy truncation cannot be reconstructed by decoding these tokens.
    """
    escapes = {"n": "\n", "r": "\r", "t": "\t", "'": "'",
               '"': '"', "\\": "\\", "$": "$"}
    out = []
    i = 0
    while len(out) < 2:
        while i < len(rest) and rest[i].isspace():
            i += 1
        if i == len(rest):
            break
        start = i
        escaped = rest.startswith('\\"', i)
        if escaped or rest[i] == '"':
            i += 2 if escaped else 1
            buf = []
            while i < len(rest) and rest[i] != '"':
                ch = rest[i]
                i += 1
                if escaped and ch == "\\":
                    if i == len(rest) or rest[i] not in escapes:
                        raise ValueError("incomplete or unknown escape")
                    ch = escapes[rest[i]]
                    i += 1
                buf.append(ch)
            if i == len(rest):
                raise ValueError("missing closing quote")
            i += 1
            if i < len(rest) and not rest[i].isspace():
                raise ValueError("characters after closing quote")
            out.append(("".join(buf), rest[start:i], escaped))
        else:
            j = i
            while i < len(rest) and not rest[i].isspace():
                i += 1
            out.append((rest[j:i], rest[start:i], False))
    if require_pair and len(out) != 2:
        raise ValueError("missing value or default")
    return out


def _unquote_pair(rest, *, require_pair=False):
    values = [token[0] for token in _cvar_tokens(rest, require_pair=require_pair)]
    return tuple((values + ["", ""])[:2])


def _invalidate_cvar_change(overrides, tokens):
    """A rejected change must not leave an old angle setting in force."""
    if len(tokens) > 1 and tokens[1] in IDENTITY_CVARS:
        name = tokens[1]  # missing dt: the setting name shifted left
    else:
        name = tokens[2] if len(tokens) > 2 else None
    if name is not None and name.lstrip("\\").startswith('"'):
        name = None  # a quoted value in the name slot cannot identify the setting
    names = IDENTITY_CVARS if name is None else ((name,) if name in IDENTITY_CVARS else ())
    return dict(overrides, **dict.fromkeys(names))  # preserve earlier view snapshots


def _identity_capture_unknown(name, token, capacity):
    """A legacy clipped numeric prefix cannot prove an effective identity cvar.

    Encoded size matters: the escaped writer can stop one byte before the plain
    boundary. A terminator/character already seen fixes the effective value
    independently of any missing suffix; keep those comparisons, not blanket
    long-value silence.
    """
    if name not in IDENTITY_CVARS:
        return False
    value, wire, escaped = token
    if not escaped and not wire.startswith('"'):
        return False
    if len(wire.encode("utf-8")) < capacity - (2 if escaped else 1):
        return False
    integer = name == "leftisright"
    i = 0
    if not integer:
        while i < len(value) and value[i] == " ":
            i += 1
    if value[i:i + 1] == "-":
        i += 1
    if value[i:i + 2] in ("0x", "0X"):
        i += 2
        digits = "0123456789abcdefABCDEF"
    elif value[i:i + 1] == "'":
        return len(value) <= i + 1
    else:
        digits = "0123456789" if integer else "0123456789."
    while i < len(value) and value[i] in digits:
        i += 1
    return i == len(value)


def _device_namespace(dtype):
    if dtype in POINTER_TYPES:
        return "pointer"
    if dtype == "joy":
        return "joystick"
    return dtype


def parse_dev_line(line):
    """'dev mouse unset "\\\\?\\HID#..."' -> ('mouse', 'unset', '\\\\?\\HID#...').

    Returns None if the line is not shaped like a device line.  The name is
    quoted by the writer (COM_QuotedString) because a Windows device path carries
    backslashes, braces and '#', so it is taken as the whole remainder rather
    than split on whitespace."""
    parts = line.split(None, 3)
    if len(parts) < 3:
        return None
    name = parts[3] if len(parts) > 3 else ""
    if len(name) >= 2 and name[0] == '"' and name[-1] == '"':
        name = name[1:-1]
    return parts[1], parts[2], name

# kind -> number of payload fields AFTER the dt.  'end' and 'truncated' are
# trailers rather than events and are handled separately.
KINDS = {
    "f": 2,     # abs seq
    "m": 3,     # dev dx dy
    "a": 3,     # dev x y
    # Patch 309 appended `prev`, "the key was already down before this event":
    # on '+' that separates a real press from OS auto-repeat, on '-' it exposes
    # an orphan release. -1 where the question does not apply (scancode -1 is
    # the release-everything sweep, 0 the unicode-only dead-key path). Variable,
    # so the length is checked in the branch.
    "+": None,  # dev scancode [prev]
    "-": None,  # dev scancode [prev]
    "x": 1,     # dev            (scancode suppressed -- console/menu had focus)
    "j": 3,     # dev axis value
    # dx dy flags pitch yaw [kpitch kyaw]  -- Patch 293 wrote the first five,
    # Patch 305 appended the last two (the non-mouse angle change). Variable, so
    # the length is checked in the branch rather than here.
    "v": None,
    "#": None,  # free text
    "!": 1,     # n
    # Patch 306: WM_INPUT reports the raw path REJECTED since the last such
    # record -- <injected> with no device handle at all, <unenum> from a real
    # device that was never enumerated. An annotation, not an event: nothing
    # here reached the game, which is the entire point of it.
    "i": 2,     # injected unenum
    # Patch 307: legacy mouse buttons ACCEPTED although raw input -- which was
    # live -- could not corroborate them. Unlike 'i', these DID reach the game.
    "b": 1,     # n
    # Patch 1424: legacy key presses no real raw keyboard report corroborated,
    # and handle-less keyboard reports (SendInput's) since the last such record.
    # The keys DID reach the game as their own '+' records. No trailer total.
    "y": 2,     # legacykeys nohandle
    # Patch 1424: keyboard observation started (1) or stopped (0) -- written on
    # every transition, so an off-and-on again still leaves a record.
    "o": 1,     # kbdobserve
    # Patch 1576: key presses in_keyguard DROPPED since the last such record (dt 0),
    # a held key's repeats once. The guard takes them out of the observer's pending
    # set, so they are not among the 'y' presses; they have no '+' record. Engines
    # since Patch 2289 drop nothing and never write it ('src' counts such keys).
    "kd": 1,    # dropped
    # Patch 468: handle-less reports ACCEPTED as precision-touchpad input since
    # the last such record, the digitizer reports that armed the window, and
    # the releases admitted outside it (at most the accepted count on the
    # line; compared with the pad's journalled presses, never faulted on).  An
    # annotation, not an event: an accepted report that carried motion is its
    # own 'm' on the touchpad's devid, and the digitizer's reports never
    # become events at all.
    "p": 3,     # accepted digitizer released
    # Patch 307: the effective legacy-suppression state CHANGED to this. The
    # header carries the state at begin; these carry every change after it,
    # because the setting is grab-scoped and therefore not constant over a run.
    "g": 1,     # nolegacylive
    # Patch 310: a render-integrity cvar was CHANGED mid-journal. Tracked by the
    # engine's modifiedcount rather than by value, so a set-and-set-back leaves
    # two of these and a start-vs-end comparison would have seen nothing.
    "c": 2,     # cvar value
    # Patch 312: the counts AS THE RING DELIVERED THEM for the frame described by
    # the 'v' that follows, written ONLY when the pipeline changed them on the way
    # through. Its ABSENCE is therefore the positive claim "nothing touched them",
    # which is the case on 100.000000% of measured honest frames.
    "d": 2,     # rawdx rawdy
    # Patch 2289, all dt 0: handle-less reports refused because a precision
    # touchpad had just reported contact, while in_rawinput_touchpad is 0 or
    # for their motion while a mouse that has moved is present (counted apart
    # from injected; never in 'i'), raw input devices that
    # arrived or left mid-journal (a re-plug, a USB KVM switch, a Bluetooth
    # reconnect), and such changes the engine's hand-off ring dropped (more than
    # it holds inside one frame).  The device name is quoted and may hold
    # spaces, so 'dev+'/'dev-' are variable and parsed in their branch.
    "po": 1,    # refused
    "dev+": None,   # abs type devid count "name"
    "dev-": None,
    "dev!": 1,  # dropped
    # Patch 2289, dt 0: input TAKEN since the last such record that no enumerated
    # device reported -- key messages and app commands, click and wheel messages
    # (both only those Windows did not report as hardware), raw reports with no
    # device handle taken for their buttons/wheel and for their motion (events on
    # the `synthetic` device), touch screen messages -- and SRC_FROM bits for
    # the sources seen. An annotation; the input itself is its own events.
    "src": 6,   # keys pointer rawbtn rawmove touch from
}

SRC_KINDS = ("keys", "clicks/wheel", "handle-less buttons/wheel", "handle-less motion", "touch screen")
SRC_FROM = ((1, "posted"), (2, "another program"), (4, "the system"), (8, "another thread"),
            (16, "keyboard hook"), (32, "no device handle"), (64, "another value"))

BACKEND_COUNT_FIELDS = {"i": ("injected", "unenum"), "b": ("legacy_presses",),
                        "p": ("touchpad", "touchpad_digitizer_reports", "touchpad_releases")}

# 'v' flag bits.  A frame with any of these set is one the yaw identity does NOT
# apply to, and saying which is the whole reason the column exists.
VF_STRAFE_X = 1     # counts went to sidemove, not yaw (+strafe / lookstrafe)
VF_STRAFE_Y = 2     # counts went to forwardmove, not pitch
VF_FREE     = 4     # the cursor was free (menu/console); counts reached neither

# The 'c'-tracked cvars (engine in_jrn_inputcvars) that check_identity reads.
# leftisright (r_xflip, alias r_mirrorworld) negates yaw downstream of the 'v'
# tap; the engine's own gate carries the same term (in_generic.c, the r_xflip
# factor in IN_Journal_CheckIdentity's pred).
# P2712: sensitivityscale is no cvar; the engine writes its changes (a scope) as a 'c' under the header's name.
IDENTITY_CVARS = ("sensitivity", "sensitivityscale", "m_yaw", "m_pitch", "m_filter", "m_accel", "leftisright")

# P2390: the keyboard turn's rates (engine in_jrn_inputcvars) and the 'kt'/'kb' fields (engine input.h KTURN_*).
# P2803: cl_yawspeed_ground, read where the 'kt' keys carry KT_GROUND; an older journal has neither.
TURN_CVARS = ("cl_yawspeed", "cl_yawspeed2", "cl_pitchspeed", "cl_anglespeedkey", "ruleset_allow_frj",
              "cl_yawspeed_ground")
(KT_SLOT_LEFT, KT_SLOT_RIGHT, KT_SLOT_LEFT2, KT_SLOT_RIGHT2, KT_SLOT_LOOKUP, KT_SLOT_LOOKDOWN, KT_SLOT_FORWARD,
 KT_SLOT_BACK) = range(8)
KT_SPEED, KT_STRAFE, KT_KLOOK, KT_GROUND = 1 << 24, 1 << 25, 1 << 26, 1 << 27
KT_KEYS = (1 << 24) - 1 | KT_SPEED | KT_STRAFE | KT_KLOOK | KT_GROUND
KB_KLOOK, KB_SPEED, KB_STRAFE = 1 << 8, 1 << 9, 1 << 10     # after the eight slots
KB_HELD = (1 << 11) - 1
KT_TOL_ABS, KT_TOL_REL = 1e-6, 1e-5   # %.6f prints the term; float32 products (CL_ClampPitch clears the accumulator)
KT_FT_MAX = 0.1                 # s: a frame this long or longer is not checked (runs stay at the tick rate, P1936)
KT_YAW_MAX = 400.0              # deg/s after the speed key; fleet journals 16 Dec: 30-170 per journal, 174 at most
KT_PITCH_MAX = 300.0            # no fleet journal turned the pitch by keyboard
KT_ANCHOR = 2e-3                # s: a frame's end may lead its 'v' (one realtime offset, fixed at the open)
KT_CHAIN = 1e-6                 # s: frames tile; what the prints and float32 frame time can round
# s: a frame's start may trail the view before it: Host_Frame's frame begins at realtime - spare, spare <=
# cl_maxfps_slop (3 ms default) and <= 0.5/maxfps (cl_main.c); the mapping onto the journal clock adds microseconds
KT_LEAD = 0.010
KB_RELEASEALL = 0.5             # s: a release this soon after a release-all ('-' scancode -1, focus loss) has no key
KB_READ = (1 << 6) - 1 | KB_KLOOK | KB_SPEED | KB_STRAFE   # 'kb' bits that change a turn (+forward/+back: under +klook)
KT_SETTINGS_MAX = 4             # distinct turn settings one window may hold before its frame is not checked
# A journal without `kturn` cannot check its keyboard term (review B N4), so one that used it is never clean.
# False keeps the old reading (those frames trusted as written).
KTURN_OLD_BLIND = True
TOUCH_GAIN = 1.75               # in_generic.c IN_MoveMouse: a touch-type pointer's counts, outside strafing


class _NativeCharUnavailable(ValueError):
    """The journal does not identify native char signedness or byte encoding."""


def q_atof(s):
    """The engine's Q_atof (common.c), which sets a cvar's value from the
    string a 'c' record carries: 0x hex, a quoted character, else digits and
    one '.' up to the first other character -- '0.3x' is 0.3, '1e2' is 1 and
    '0x' is 0, where float() raises or says 100.  Header values are %.9g
    numbers and stay float()."""
    i, n = 0, len(s)
    while i < n and s[i] == " ":
        i += 1
    sign = 1.0
    if i < n and s[i] == "-":
        sign, i = -1.0, i + 1
    val = 0.0
    if s[i:i + 2] in ("0x", "0X"):
        i += 2
        while i < n and s[i] in "0123456789abcdefABCDEF":
            val = val * 16 + int(s[i], 16)
            i += 1
        return val * sign
    if s[i:i + 1] == "'":
        char = ord(s[i + 1]) if i + 1 < n else 0
        if char > 127:
            # Native str[1] is one char byte, NOT this Unicode codepoint.
            raise _NativeCharUnavailable("unrecorded native quoted-byte value")
        return sign * char
    decimal, total = -1, 0
    while i < n:
        c = s[i]
        i += 1
        if c == ".":
            decimal = total
            continue
        if not "0" <= c <= "9":
            break
        val = val * 10 + (ord(c) - 48)
        total += 1
    while decimal != -1 and total > decimal:
        val /= 10
        total -= 1
    return val * sign

def _q_atoi_or(s, dflt):
    try:
        return q_atoi(s)
    except (ValueError, TypeError):
        return dflt


def _scope_scale(s):
    """P2712: whether the game can have set this sensitivityscale (15/90 * .05 = .0083 to 40/90 * 5 = 2.22)."""
    try:
        return 0.008 <= q_atof(s) <= 2.23
    except ValueError:
        return False


def q_atoi(s):
    """The engine's Q_atoi (common.c), which sets a cvar's .ival -- what r_xflip
    (leftisright) is tested by.  No leading-space skip, '-', 0x hex, a quoted
    character, else digits to the first other character, kept as its low 32 bits
    (so "-1" is 4294967295): only zero against non-zero is meaningful. It cannot
    fail, so no value can make a reader that uses it abstain."""
    i, n, sign, val = 0, len(s), 1, 0
    if i < n and s[i] == "-":
        sign, i = -1, i + 1
    if s[i:i + 2] in ("0x", "0X"):
        i += 2
        while i < n and s[i] in "0123456789abcdefABCDEF":
            val = (val * 16 + int(s[i], 16)) & 0xFFFFFFFF
            i += 1
    elif s[i:i + 1] == "'":
        val = ord(s[i + 1]) if i + 1 < n else 0
    else:
        while i < n and "0" <= s[i] <= "9":
            val = (val * 10 + ord(s[i]) - 48) & 0xFFFFFFFF
            i += 1
    if val >= 0x80000000:
        val -= 0x100000000
    return (sign * val) & 0xFFFFFFFF


# Kinds that are input events, i.e. what the trailer's `events` counts.  'f' is a
# frame, '#' and '!' are annotations, and none of the three is an event.
EVENT_KINDS = {"m", "a", "+", "-", "x", "j"}

# How far the running sum of dt may sit from an absolute, in seconds.  This is a
# FIXED number and not a per-line allowance: the writer carries its truncation
# remainder forward, so the residual is under one microsecond for any file
# length.  Two of those covers the %.6f the absolute is printed at.
TIME_EPS = 2e-6


def _finite_clock(value):
    value = float(value)
    if not math.isfinite(value):
        raise ValueError("non-finite clock")
    return value


def _native_unsigned_count(token):
    value = int(token)
    # Native closing/drop counters use %u; appended backend fields have -1 sentinels.
    if not 0 <= value <= 0xFFFFFFFF:
        raise ValueError("outside native unsigned count range")
    return value


def _native_report_delta(token):
    value = int(token)
    # Monotone count deltas use signed %i; backend -1 belongs to the trailer.
    if not 0 <= value <= 0x7FFFFFFF:
        raise ValueError("outside native non-negative report range")
    return value


class Report:
    def __init__(self, path):
        self.path = path
        self.faults = []
        self.notes = []
        self.info = {}

    def fault(self, msg):
        self.faults.append(msg)

    def note(self, msg):
        self.notes.append(msg)

    @property
    def ok(self):
        return not self.faults


def _digits(s):
    """P2152: ASCII decimal of at most 20 digits (a 64-bit count). str.isdigit() also admits '²' (int() raises) and
    other scripts' digits (int() reads them as the ASCII number), and int() raises past 4300 digits."""
    return len(s) <= 20 and s.isascii() and s.isdigit()


def _devid(s):
    """P2152: a device id as IN_Journal_DeviceLine writes it: '-', 'unset' or %u (no sign, no leading zero)."""
    return s in ("-", "unset") or (_digits(s) and len(s) <= 10 and (s == "0" or s[0] != "0") and int(s) <= 0xFFFFFFFF)


def check_hid(path, verbose=False, *, data=None, angle_authority=None):
    r = Report(path)
    try:
        return _check_hid(r, path, verbose, data=data, angle_authority=angle_authority)
    except OSError:
        raise
    except Exception as exc:
        # P2152: no rule withdraws a fault, so one found before a later error stands (callers read a raise as
        # BLIND, which lost it). The measurements stop with the error and are dropped. With no fault the raise
        # is kept: nothing was judged.
        if not r.faults:
            raise
        out = Report(path)
        out.faults = list(r.faults)
        out.notes = list(r.notes) + ["the journal check stopped early (%s); the faults found before it stand"
                                     % type(exc).__name__]
        out.info = {"stopped_early": type(exc).__name__,
                    "identity": "not judged: the journal check stopped early (%s)" % type(exc).__name__}
        return out


def _check_hid(r, path, verbose, *, data, angle_authority):
    # A receipt caller has already hashed these bytes. Never reopen its path.
    stream = (open(path, "r", encoding="utf-8", errors="replace") if data is None
              else io.StringIO(data.decode("utf-8", errors="replace"), newline=None))
    with stream as f:
        lines = [l.rstrip("\n").rstrip("\r") for l in f]

    if not lines:
        r.fault("empty file")
        return r

    magic = lines[0].split()
    if len(magic) != 2 or magic[0] != "FTESURF-HID":
        r.fault("first line is not 'FTESURF-HID <version>': %r" % lines[0][:60])
        return r
    try:
        ver = int(magic[1])
    except ValueError:
        r.fault("version is not a number: %r" % magic[1])
        return r
    if ver != 1:
        r.fault("unknown version %d (this tool knows 1)" % ver)
        return r
    r.info["version"] = ver

    # ---- header ------------------------------------------------------------
    head = {}
    devs = []              # Patch 303: repeating, so a list and not `head`
    rendercvars = []       # Patch 310: (name, value, default)
    inputcvars = []        # Patch 312: (name, value, default) -- the input pipeline
    left_capture_unknown = False
    cvar_changes = []      # Patch 310/312: (name, value), in order
    modules = []           # Patch 1577: (class, file) as the journal began
    modules_late = []      # ...and `module+`, loaded during it
    bad_modules = False
    hooks = []             # Patch 1586: (kind, site, class, owner, hops)
    hookskips = []         # ...(what, why)
    hooks_sum = None       # ...the `hooks` summary's ten numbers
    keytimes = None        # Patch 1594: (press buckets, release buckets, releases alone, extras)
    bad_keytimes = False
    bad_hooks = False
    i = 1
    while i < len(lines):
        parts = lines[i].split(None, 1)
        if not parts:
            i += 1
            continue
        if parts[0] == "begin":
            i += 1
            break
        if parts[0] in ("render", "input"):
            # render/input <cvar> "<value>" "<default>"; `-` where the cvar does
            # not exist in that build -- NOT 0, which would be a real value.
            # Patch 312 added `input` in the identical shape but under its own
            # key, because the two answer different questions -- what the player
            # could SEE, versus what their counts BECAME -- and a reader must be
            # able to tell them apart without a table of its own.
            rp = lines[i].split(None, 2)
            if len(rp) < 3:
                r.fault("malformed %r line: %r" % (parts[0], lines[i]))
            else:
                try:
                    tokens = _cvar_tokens(rp[2], require_pair=True)
                    val, dfl = tokens[0][0], tokens[1][0]
                except ValueError as exc:
                    r.fault("malformed quoted cvar in %r header: %s" % (parts[0], exc))
                else:
                    (rendercvars if parts[0] == "render"
                     else inputcvars).append((rp[1], val, dfl))
                    if parts[0] == "input" and rp[1] == "leftisright":
                        left_capture_unknown |= _identity_capture_unknown("leftisright", tokens[0], 64)
            i += 1
            continue
        if parts[0] == "module":
            mp = lines[i].split()
            if len(mp) != 3 or mp[1] not in MODULE_CLASSES:
                bad_modules = True
            else:
                modules.append((mp[1], mp[2]))
            i += 1
            continue
        if parts[0] == "dev":
            d = parse_dev_line(lines[i])
            if d is None:
                r.fault("malformed 'dev' line: %r" % lines[i])
            else:
                devs.append(d)
            i += 1
            continue
        hvalue = parts[1] if len(parts) > 1 else ""
        if parts[0] == "kturn" and parts[0] in head:
            r.fault("a second 'kturn' header line (the engine writes one)")
        if parts[0] == "anglecause" and (parts[0] in head or
                lines[i] != "anglecause " + hvalue.strip()):
            r.fault("duplicate/noncanonical anglecause declaration")
            head[parts[0]] = "invalid"
        else:
            head[parts[0]] = hvalue
        if parts[0] not in HEAD_V1 and parts[0] not in HEAD_P293 \
           and parts[0] not in HEAD_P301 and parts[0] not in HEAD_P303 \
           and parts[0] not in HEAD_P307 and parts[0] not in HEAD_P310 \
           and parts[0] not in HEAD_P468 and parts[0] not in HEAD_P1424 \
           and parts[0] not in HEAD_P1577 and parts[0] not in HEAD_P1586 \
           and parts[0] not in HEAD_P1594 and parts[0] not in HEAD_P2390 \
           and parts[0] not in HEAD_P3041:
            r.note("unknown header key %r" % parts[0])
        i += 1
    else:
        r.fault("no 'begin' line")
        return r

    for k in ("map", "base"):
        if k not in head:
            r.fault("header has no %r" % k)
    if r.faults:
        return r

    r.info["map"] = head["map"]
    if "kmice" in head:
        r.info["mice_plugged_in"] = head["kmice"]
    try:
        r.info["base"] = _finite_clock(head["base"])
    except ValueError:
        r.fault("base is not a finite number: %r" % head["base"])
        return r

    if left_capture_unknown:
        head["leftisright"] = None
        r.fault("header: leftisright capture unavailable at legacy boundary; "
                "exact identity unproved")
        r.info["identity_capture_unavailable"] = ["leftisright"]

    # Patch 387: a Linux journal. Decided by the device table, not by a value a
    # Windows player can set, and never when the table holds a Windows name (a
    # spliced x11 line must not silence the Windows faults below).
    nonwin = (any(t == "keyboard" and n in NONWIN_KEYBOARDS for t, _, n in devs)
              and not any(n.startswith("\\") or n in WINDOWS_PSEUDO
                          for _, _, n in devs))
    if nonwin:
        names = set((t, n) for t, _, n in devs)
        if ("keyboard", "wayland") in names:
            r.info["input_backend"] = "Wayland (one merged seat)"
        elif ("mouse", "x11") in names:
            r.info["input_backend"] = "X11 core pointer (OS-accelerated)"
        elif ("mouse", "dga") in names:
            r.info["input_backend"] = "X11 DGA"
        else:
            r.info["input_backend"] = "X11 XInput2"

    raw = head.get("rawinput", "?")
    r.info["rawinput"] = raw
    if nonwin:
        pass    # Patch 387: in_rawinput is a Windows cvar; -1 (and pre-387 0) = no such request
    elif raw == "0":
        r.note("rawinput 0 -- the mouse column is per-FRAME deltas already summed "
               "by the OS (GetCursorPos recentre), not per-report. No conclusion "
               "about report rate or delta shape may be drawn from this file.")
    elif raw not in ("1",):
        r.note("rawinput %r -- unknown mode" % raw)

    # Patch 301.  THE REQUEST AND THE GRANT, and the pair is the point.
    #
    # `rawinput 1` with `rawmice 0` is the case this key was added for: the cvar
    # was set, INS_RawInput_Init enumerated and bound nothing (no enumerable
    # mouse, an RDP session, a missing user32 export, a refused registration),
    # and the engine silently fell back to the GetCursorPos recentre.  Every
    # delta in the file is then OS-summed and OS-ACCELERATED while the header's
    # own `rawinput` key says otherwise.  Before 301 this file was indisguishable
    # from a strict-profile recording.
    #
    # It is a FAULT and not a note, unlike bare `rawinput 0`.  A player who turns
    # raw input off has made a visible choice and the file says so; this is a file
    # whose two statements about its own provenance CONTRADICT each other, and the
    # identity check further down would be validating arithmetic against
    # accelerated deltas without knowing it.
    #
    # -1 IS NOT 0.  It means the platform backend does not report the figure --
    # in_generic.c is cross-platform and only in_win.c maintains these -- so an
    # SDL or X11 journal says -1 and must not be read as "found no mouse".
    # Absence of a measurement is not a measurement of zero.
    # (Patch 387: X11 and Wayland now report it; see `nonwin`.)
    if "rawmice" in head:
        try:
            mice = int(head["rawmice"])
            kbds = int(head.get("rawkbds", -1))
        except ValueError:
            r.fault("header 'rawmice'/'rawkbds' are not numbers: %r / %r"
                    % (head.get("rawmice"), head.get("rawkbds")))
        else:
            r.info["rawmice"] = "not reported by backend" if mice < 0 else str(mice)
            r.info["rawkbds"] = "not reported by backend" if kbds < 0 else str(kbds)
            if nonwin:
                if mice == 0:
                    r.note("rawmice 0 on a non-Windows backend: no XInput2 relative "
                           "pointer was bound when the journal began (x11_allow_xi2 0, "
                           "-noxi2, no XInput2, a Wayland compositor without "
                           "relative-pointer/pointer-constraints, or no mouse plugged "
                           "in at that moment). Until one is bound, pointer motion is "
                           "OS-accelerated core/compositor motion. Before Patch 2289 the "
                           "client published this count as its grant and the server "
                           "demoted such a run (TF_NOPROFILE); since then the grant is "
                           "whether the raw path is available.")
            elif raw == "1" and mice == 0:
                r.fault("rawinput 1 but rawmice 0 -- raw input was REQUESTED and "
                        "never granted, so every delta here is an OS-summed, "
                        "OS-accelerated GetCursorPos delta. The header's own "
                        "'rawinput 1' does not describe this file.")
            if raw == "0" and mice > 0 and not nonwin:
                r.fault("rawinput 0 but rawmice %d -- the cvar and the bound "
                        "device count disagree in the impossible direction; one "
                        "of the two was written from stale state." % mice)

    rawkbd = head.get("rawkbd", "?")
    r.info["rawkbd"] = rawkbd
    # The auto-repeat warning applies only to a file that cannot separate them
    # itself. Engine Patch 309 added the `prev` column, so on a current file the
    # counts are exact and repeating this caveat would tell a reader to distrust
    # a number that is now correct. Emitted from the body, where `saw_prev` is
    # known -- see the press/repeat section.
    # Patch 387: never on Linux -- the note it selects names WM_KEYDOWN.
    r.info["rawkbd_legacy"] = (rawkbd == "0") and not nonwin

    # The synth flag is read here but REPORTED in the body section, because
    # engine Patch 311 names the source in a note and the notes are not parsed
    # until then. Before 311 the only thing that could set this flag was the
    # in_journal_synth command, so the old wording asserted that -- and it would
    # now be wrong on exactly the files that matter, because 311 made a PLUGIN
    # able to set it too. Same trap as "absent is not zero": a message that was
    # true when written becomes a false attribution when the world widens.
    synthflag = head.get("synth", "0") != "0"

    # ---- body --------------------------------------------------------------
    clock = 0.0          # running sum of dt, seconds since base
    bad_clock = False   # no timing measurements from unusable clock records
    bad_boundary_clock = False  # unsupported shape withholds closure, not prefix rates
    bad_close_time = False  # finite but contradictory whole duration
    bad_trunc_time = False  # cap exists even if its absolute timestamp disagrees
    prefix_clock = None     # recorded relative prefix before the closing delta
    events = 0
    frames = 0
    dropped = 0
    bad_loss = False  # no complete loss measurement from rejected declarations
    bad_backend_counts = set()  # unavailable whole quantities, never a subtotal/0
    hidden = 0
    injected = 0        # Patch 306: summed from the 'i' records
    unenum = 0
    saw_i = False
    legacybtn = 0       # Patch 307: summed from the 'b' records
    saw_b = False
    legacykeys = 0      # Patch 1424: summed from the 'y' records
    keydropped = 0      # Patch 1576: summed from the 'kd' records
    kbdnohandle = 0
    saw_y = False
    obs_changes = []    # Patch 1424: every 'o' (observation started/stopped), in order
    padacc = 0          # Patch 468: summed from the 'p' records
    padrep = 0
    padrel = 0
    saw_p = False
    padoff = 0          # Patch 2289: summed from the 'po' records
    bad_padoff = False
    srctot = [0] * len(SRC_KINDS)   # Patch 2289: summed from the 'src' records
    srcfrom = 0
    saw_src = False
    bad_src = False
    devchanges = []     # Patch 2289: (lineno, '+'/'-', abs, type, devid, count, name) from 'dev+'/'dev-'
    devlost = 0         # Patch 2289: summed from the 'dev!' records
    bad_devlost = False
    presses = 0         # Patch 309: '+' with prev 0 -- a key actually pressed
    repeats = 0         # Patch 309: '+' with prev 1 -- OS auto-repeat
    orphan_rel = 0      # Patch 309: '-' with prev 0 -- a release with no press
    saw_prev = False
    legacy_states = []  # Patch 307: every 'g' transition, in order
    trailer = None
    # Recognized boundaries survive unusable clocks/fields.
    end_seen = False
    tick_next = 0           # P2280: the command after the last 'tk' record's
    truncated = None
    cap_seen = False
    first_f = None
    last_f = None
    seqs = []
    cframes = []         # P2391: (line, label, abs) of every `f`, for the command join
    notes_seen = []
    dts = []
    views = []           # (lineno, dx, dy, flags, pitch, yaw, kpitch, kyaw, idover)
    angle_trace = AngleCauseTrace() if head.get("anglecause") == "1" else None
    if angle_trace is not None:
        angle_trace.frames = cframes
    # The identity's constants as of each 'v': {} = the header's, else the 'c'
    # overrides in force.  The engine writes a 'c' above the first 'v' that used
    # the new value (IN_Journal_View calls IN_Journal_RenderCvars first).
    idover = {}
    # Patch 312: one entry per closed 'v' window --
    # (lineno, sum_mx, sum_my, raw_x, raw_y, flags, n_m, n_a, had_d)
    joins = []
    j_mx = j_my = 0.0    # running sum of this window's 'm' counts
    j_ax = j_ay = 0.0    # P2170: magnitudes of the window's reports %g may have rounded (fractional or >= 1e6)
    j_hx = j_hy = 0.0    # P2170: what %g can have rounded off each of the window's reports, summed
    j_nm = j_a = 0       # how many 'm' and 'a' records fell in it
    j_raw = None         # the window's 'd' record, if it had one
    j_devs = set()       # P2390: pointer devids whose 'm'/'a' records fell in this window
    dwins = []           # P2390: (vline, raw, (vdx, vdy), flags, devs, xflip) for each 'd' window
    kt_pending = None    # P2390: the 'kt' waiting for its 'v' (it must be the next record)
    kturn_chk = KTurnCheck(head.get("kturn") == "1")   # P2390: judged frame by frame as each 'v' arrives
    kt_apart = False     # P2390: a 'kt' since the last 'v' had another record after it
    kcv = {n: v for (n, v, d) in inputcvars if n in TURN_CVARS and d != "-"}
    turn_changed = False
    lir_val = next((v for (n, v, d) in inputcvars if n == "leftisright" and d != "-"), "0")
    kcv = dict(kcv, leftisright=lir_val)    # the sign travels with the speeds (a threaded 'c' can lead its 'kt')
    kcv_win = [kcv]      # the distinct turn settings seen in this window, oldest first
    kb_held = None       # P2390: from the 'kb' records
    kb_changes = []      # ...(bit, now held, key) since the last 'v'
    kb_bad = []          # ...lines whose change no key event explains, or the typed/alias ones: (line, why)
    key_edges = {}       # (scancode, '+'/'-') -> count since the last 'v': each backs one 'kb'
    first_window = True  # before the first 'v': the opening frame drained its keys before the journal opened
    x_edges = 0          # 'x' records since the last 'v' (a key the console or chat took): each backs one release
    releaseall = None    # clock of the last '-' with scancode -1 (the focus-loss release-all)
    v_prev = ()          # clocks of the last two 'v' records
    threaded = any(n == "cl_threadedphysics" and v != "-" and _q_atoi_or(v, 1) for (n, v, d) in inputcvars)
    xflip_moved = False  # a 'c in_xflip' in this window
    xflip_val = next((v for (n, v, d) in inputcvars if n == "in_xflip" and d != "-"), "0")
    bad_pointer = False  # no complete counts join from unusable coordinates
    noncanon = 0         # P2170: count tokens the engine's %g would not print (in_generic.c prints m/v counts with %g)
    bad_observers = set()  # unusable d/v arithmetic must not become measurements
    bad_key_observer = False  # lost state/counts cannot establish whole-run coverage
    devmaps = []         # (type, id, name) -- Patch 303, the resolved table
    # devid -> event count, for the attribution check below.  SPLIT BY CLASS,
    # and that split is a bug fix rather than tidiness -- see the device section.
    # A key event's devid is not a device identity at all on the legacy path.
    devids_used = {}        # pointer devices: m / a, never j
    devids_joy = {}         # independent joystick namespace: j
    devids_key = {}         # keyboards: + / - / x
    devids_btn = {}         # Patch 468: raw mouse buttons, by their pointer's devid
    devids_btnplus = {}     # ...and the presses among them

    for lineno in range(i, len(lines)):
        s = lines[lineno].strip()
        if not s:
            continue
        tok = s.split()
        kind = tok[0]
        if kt_pending is not None and kind not in ("v", "kt"):
            kt_apart = True     # P2390: the engine writes the 'v' next
            kt_pending = None

        if angle_trace is not None and kind in angle_trace.kinds:
            if end_seen or cap_seen:
                angle_trace.bad = True
                r.fault("line %d: angle annotation after closing boundary" % (lineno + 1))
            else:
                try:
                    angle_trace.capture(tok, lineno + 1, len(views))
                except (ValueError, IndexError) as exc:
                    angle_trace.bad = True
                    r.fault("line %d: %s" % (lineno + 1, exc))
            continue

        if kind == "end":
            if end_seen:
                r.fault("line %d: a second 'end' record" % (lineno + 1))
                continue
            end_seen = True
            # end <dt> <abs> <events> <frames> <dropped> <hidden>
            #                                  [<injected> <unenum> [<legacybtn> [<touchpad> <padreports>]]]
            # Patch 306 appended the last two. A pre-306 file has 7 tokens and
            # is not faulted for it -- absent is NOT zero, and a reader that
            # treated it as zero would report "no injection seen" about a file
            # that could not see any.
            if len(tok) not in (7, 9, 10, 12):
                bad_boundary_clock = True
                r.fault("line %d: 'end' has %d fields, expected 7 (pre-306), "
                        "9 (pre-307), 10 (pre-468) or 12" % (lineno + 1, len(tok)))
                continue
            try:
                dt = int(tok[1])
                if dt < 0:
                    raise ValueError("negative clock delta")
                elapsed = _finite_clock(clock + dt / 1000000.0)
                # Every counter is validated separately; none can poison this clock.
                pending = [_finite_clock(tok[2])] + tok[3:]
            except (ValueError, OverflowError):
                bad_clock = True
                r.fault("line %d: 'end' has an unusable clock" % (lineno + 1))
                continue
            prefix_clock = clock
            trailer, clock = pending, elapsed
            continue

        if kind == "truncated":
            # The producer emits one cap marker, before the closing trailer.
            if end_seen:
                r.fault("line %d: 'truncated' after 'end'" % (lineno + 1))
                continue
            if cap_seen:
                r.fault("line %d: a second 'truncated' record" % (lineno + 1))
                continue
            cap_seen = True
            # truncated <dt> <abs>
            if len(tok) != 3:
                bad_boundary_clock = True
                r.fault("line %d: 'truncated' has %d fields, expected 3"
                        % (lineno + 1, len(tok)))
                continue
            try:
                dt = int(tok[1])
                if dt < 0:
                    raise ValueError("negative clock delta")
                elapsed = _finite_clock(clock + dt / 1000000.0)
                absolute = _finite_clock(tok[2])
            except (ValueError, OverflowError):
                bad_clock = True
                r.fault("line %d: 'truncated' has an unusable clock or non-numeric field" % (lineno + 1))
            else:
                clock, truncated = elapsed, absolute
                if abs(absolute - elapsed) > TIME_EPS:
                    bad_trunc_time = True
                    r.fault("line %d: truncation says t=%.6f but the recorded dt sum is %.6f"
                            % (lineno + 1, absolute, elapsed))
            continue

        if kind == "devmap":
            # Patch 303: the resolved devid->device table, written immediately
            # before the trailer.  UNTIMESTAMPED, like the header's `dev` lines,
            # so it is taken here rather than falling through to the dt parse
            # below -- which would read "devmap keyboard - ..." as a record whose
            # dt is the word `keyboard`.
            if end_seen:
                r.fault("line %d: 'devmap' after 'end'" % (lineno + 1))
                continue
            d = parse_dev_line(lines[lineno])
            if d is None:
                r.fault("line %d: malformed 'devmap' line" % (lineno + 1))
            elif not _devid(d[1]):
                r.fault("line %d: 'devmap' id %r is not one the engine writes ('-', 'unset' or %%u)"
                        % (lineno + 1, d[1][:24]))
            else:
                devmaps.append(d)
            continue

        if kind == "module+":
            # Patch 1577: untimestamped, beside devmap, so taken before the dt parse.
            if end_seen:
                r.fault("line %d: 'module+' after 'end'" % (lineno + 1))
                continue
            if len(tok) != 3 or tok[1] not in MODULE_CLASSES:
                bad_modules = True
            else:
                modules_late.append((tok[1], tok[2]))
            continue

        if kind == "keytimes":
            # Patch 1594: untimestamped, beside module+, so taken before the dt parse.
            if end_seen:
                r.fault("line %d: 'keytimes' after 'end'" % (lineno + 1))
                continue
            if truncated is not None:
                r.note("line %d: 'keytimes' after the journal was truncated -- the engine never writes that"
                       % (lineno + 1))
            try:
                vals = [_native_unsigned_count(x) for x in tok[1:18]]     # P2152: written %i; this bound is looser
                extra = [_native_unsigned_count(x) for x in tok[18:21]]
            except ValueError:
                vals, extra = [], []
            if len(vals) != 17 or min(vals + extra + [0]) < 0 or keytimes is not None:
                bad_keytimes = True
            else:
                keytimes = (vals[0:8], vals[8:16], vals[16], extra)
            continue

        if kind in ("hook", "hookskip", "hooks"):
            # Patch 1586: untimestamped, beside module+, so taken before the dt parse.
            if end_seen:
                r.fault("line %d: %r after 'end'" % (lineno + 1, kind))
                continue
            if kind == "hook":
                if len(tok) < 6 or tok[1] not in HOOK_KINDS or tok[3] not in HOOK_CLASSES or not _digits(tok[5]):
                    bad_hooks = True
                else:
                    hooks.append((tok[1], tok[2], tok[3], tok[4], int(tok[5])))
            elif kind == "hookskip":
                if len(tok) < 3:
                    bad_hooks = True
                else:
                    hookskips.append((tok[1], tok[2]))
            else:
                try:
                    vals = [int(x) for x in tok[1:11]]
                    vals.append(int(tok[11]) if len(tok) > 11 else 0)   # inflight: absent before review 3
                except ValueError:
                    vals = []
                if len(vals) != 11 or hooks_sum is not None:
                    bad_hooks = True
                else:
                    hooks_sum = vals
            continue

        if kind == "lw":
            # Patch 1938: 'lw <dt> <mode> <max> <positional>', dt 0 -- the r_latewarp in force, written at journal open
            # and whenever it changes (a run latches it at its start).  DISPLAY ONLY: the counts and angles of every
            # other record are what the game simulated, so this is a note and never a verdict input; an older hidcheck
            # notes it as an unknown kind, and both give the same verdict.
            r.info.setdefault("latewarp", []).append(" ".join(tok[2:5]))
            r.note("line %d: r_latewarp %s in force (mode, max deg, positional; display only)"
                   % (lineno + 1, " ".join(tok[2:5])))
            continue

        if kind == "lwraise":
            # Patch 1938: 'lwraise <dt> <n> <max_us>' at journal close -- r_latewarp 2's forwarded reports whose arrival
            # stamp the client raised so time never runs backwards, and the largest raise.  A note, never a verdict input.
            # The fourth value (later in Patch 1938's review): lines the client clamped to dt 0 anyway, which would hide
            # a backwards stamp from this tool -- it must be 0, and a nonzero one is reported, not judged.
            r.info["latewarp_raised"] = " ".join(tok[2:5])
            r.note("line %d: %s forwarded mouse stamps raised to keep order, max %s us; %s lines clamped to dt 0 "
                   "(r_latewarp 2; display only)"
                   % (lineno + 1, tok[2] if len(tok) > 2 else "?", tok[3] if len(tok) > 3 else "?",
                      tok[4] if len(tok) > 4 else "?"))
            continue

        if kind == "tkon":
            # P2280: 'tkon <dt> <0|1> <seq> <frame>', dt 0: tick input active or not from command seq, CL_SendCmd
            # frame <frame>, and at the open.
            if end_seen or cap_seen:
                r.fault("line %d: 'tkon' record after %r" % (lineno + 1, "end" if end_seen else "truncated"))
            elif tick_state_fields(tok) is None:
                r.fault("line %d: unusable 'tkon' record (the engine writes dt 0, a state 0 or 1, a command and a frame)"
                        % (lineno + 1))
            continue

        if kind == "tk":
            # P2280: 'tk <dt> <frame> <seq> <n> <slot> <framems> <fmsum> <lag> <aimed> <fp> <fy> <tp> <ty>', dt 0: one
            # frame's commands while tick input is active (engine IN_Journal_TickSlots). reccheck judges them against
            # the recording; here only the shape, as for any record. Not an event, no trailer total; an older hidcheck
            # notes an unknown kind.
            tk = tick_slot_fields(tok)
            if end_seen or cap_seen:
                r.fault("line %d: 'tk' record after %r" % (lineno + 1, "end" if end_seen else "truncated"))
            elif tk is None:
                r.fault("line %d: unusable 'tk' record (the engine writes dt 0 and eleven fields in range)"
                        % (lineno + 1))
            elif tk[1] < tick_next:
                r.fault("line %d: 'tk' commands %d.. overlap the previous record's (next was %d); the engine numbers "
                        "them in order" % (lineno + 1, tk[1], tick_next))
            else:
                tick_next = tk[1] + tk[2]
                r.info["tickinput"] = r.info.get("tickinput", 0) + 1
            continue

        if kind == "kt":
            # P2390 (HEAD_P2390). Not an event, no trailer total; an older hidcheck notes an unknown kind.
            try:
                if len(tok) not in (5, 6, 7) or tok[1] != "0":
                    raise ValueError
                kt = (lineno + 1, float(tok[2]), None if tok[3] == "-" else float(tok[3]), int(tok[4]),
                      float(tok[5]) if len(tok) > 5 else 0.0, int(tok[6]) if len(tok) > 6 else 1)
                if not (all(math.isfinite(x) for x in (kt[1], kt[4])) and (kt[2] is None or
                        math.isfinite(kt[2]) and kt[2] >= 0) and
                        0 <= kt[3] <= KT_KEYS and not kt[3] & ~KT_KEYS and kt[5] >= 1):
                    raise ValueError
            except ValueError:
                r.fault("line %d: unusable 'kt' record (the engine writes dt 0, a frame end and time, its keys, a "
                        "rotate share and a count)" % (lineno + 1))
                bad_observers.add("v")
                continue
            if end_seen or cap_seen:
                r.fault("line %d: 'kt' record after %r" % (lineno + 1, "end" if end_seen else "truncated"))
            elif kt_pending is not None:
                r.fault("line %d: a second 'kt' before one 'v' (the engine writes one per view)" % (lineno + 1))
            kt_pending = kt + (kb_held,)
            continue

        if kind == "kb":
            # P2390 (HEAD_P2390): the turn buttons held changed.
            try:
                if len(tok) != 4 or tok[1] != "0":
                    raise ValueError
                held, key = int(tok[2]), int(tok[3])
                if not 0 <= held <= KB_HELD or key < -2:
                    raise ValueError
            except ValueError:
                r.fault("line %d: unusable 'kb' record (the engine writes dt 0, a held mask and a key)" % (lineno + 1))
                kb_bad.append((lineno + 1, "unusable"))
                continue
            if (key == -2) != (kb_held is None):
                r.fault("line %d: 'kb' key -2 marks the journal's open, and only the first 'kb' carries it"
                        % (lineno + 1))
            if key == -2 and (views or frames):
                r.fault("line %d: the open-state 'kb' after the journal's first frame" % (lineno + 1))
            if key == -2 and kb_held is None:
                # a turn command can run in the opening frame before in_journal_begin (binds run first), so the
                # first frame may show any press or release (seeds, not changes a key must back)
                kb_changes = [(bit, now, -2) for bit in range(11) for now in (0, 1)]
            elif kb_held is not None:
                ups, downs = (held ^ kb_held) & held, (held ^ kb_held) & ~held
                for bit in range(11):
                    if (held ^ kb_held) >> bit & 1:
                        kb_changes.append((bit, held >> bit & 1, key))
                read = KB_READ | ((1 << KT_SLOT_FORWARD | 1 << KT_SLOT_BACK) if (held | kb_held) & KB_KLOOK else 0)
                why = None
                if key >= 0 and first_window:
                    pass    # the opening frame drains its key events before Cbuf opens the journal
                elif key >= 0:
                    # one non-repeat key event of this scancode in this window, in its direction; a KeyDown can
                    # also release its anti-key and a KeyUp restore it (one press and one release at most)
                    n = next((e for e in (((key, "+") if ups else None), ((key, "-") if downs else None))
                              if e is not None and key_edges.get(e)), None)
                    if n is not None and bin(ups).count("1") <= 1 and bin(downs).count("1") <= 1:
                        key_edges[n] -= 1
                    else:
                        why = "no key event"
                else:
                    why = "typed or alias"
                if why and not ups:     # a release the console or chat took, or a focus-loss release-all
                    if x_edges:
                        x_edges -= 1
                        why = None
                    elif releaseall is not None and clock - releaseall <= KB_RELEASEALL:
                        why = None
                if why and (ups | downs) & read:
                    kb_bad.append((lineno + 1, why))
            kb_held = held
            continue

        if kind not in KINDS:
            r.note("line %d: unknown record kind %r" % (lineno + 1, kind))
            continue

        if end_seen:
            r.fault("line %d: %r record after 'end'" % (lineno + 1, kind))
            continue
        if cap_seen:
            r.fault("line %d: %r record after 'truncated'" % (lineno + 1, kind))
            continue

        if len(tok) < 2:
            r.fault("line %d: %r has no dt" % (lineno + 1, kind))
            bad_backend_counts.update(BACKEND_COUNT_FIELDS.get(kind, ()))
            if kind in ("m", "a"):
                bad_pointer = True
            if kind == "!":
                bad_loss = True
            if kind in ("y", "o"):
                bad_key_observer = True
            if kind == "c":
                idover = _invalidate_cvar_change(idover, tok)
            if kind in ("d", "v"):
                bad_observers.add(kind)
            continue
        try:
            dt = int(tok[1])
        except ValueError:
            bad_clock = True
            r.fault("line %d: dt is not an integer: %r" % (lineno + 1, tok[1]))
            bad_backend_counts.update(BACKEND_COUNT_FIELDS.get(kind, ()))
            if kind == "!":
                bad_loss = True
            if kind in ("y", "o"):
                bad_key_observer = True
            if kind == "c":
                idover = _invalidate_cvar_change(idover, tok)
            if kind in ("m", "a"):
                bad_pointer = True
            if kind in ("d", "v"):
                bad_observers.add(kind)
            continue
        if dt < 0:
            bad_clock = True
            r.fault("line %d: negative dt %d -- time does not run backwards"
                    % (lineno + 1, dt))
            bad_backend_counts.update(BACKEND_COUNT_FIELDS.get(kind, ()))
            if kind == "!":
                bad_loss = True
            if kind in ("y", "o"):
                bad_key_observer = True
            if kind == "c":
                idover = _invalidate_cvar_change(idover, tok)
            if kind in ("m", "a"):
                bad_pointer = True
            if kind in ("d", "v"):
                bad_observers.add(kind)
            continue
        dts.append(dt)
        try:
            clock = _finite_clock(clock + dt / 1000000.0)
        except (ValueError, OverflowError):
            bad_clock = True
            r.fault("line %d: unusable clock delta; timing unavailable" % (lineno + 1))
            # Still parse finite payloads; losing a clock is not losing counts.

        want = KINDS[kind]
        if want is not None and (len(tok) < 2 + want if kind == "c"
                                 else len(tok) != 2 + want):
            r.fault("line %d: %r has %d fields, expected %d"
                    % (lineno + 1, kind, len(tok), 2 + want))
            bad_backend_counts.update(BACKEND_COUNT_FIELDS.get(kind, ()))
            if kind == "!":
                bad_loss = True
            if kind in ("y", "o"):
                bad_key_observer = True
            if kind == "c":
                idover = _invalidate_cvar_change(idover, tok)
            if kind in ("m", "a"):
                bad_pointer = True
            if kind == "d":
                bad_observers.add(kind)
            if kind == "src":
                bad_src = True
            if kind == "dev!":
                bad_devlost = True
            continue

        # Parse BOTH coordinates before changing the window. The catch-all only
        # counts/attributes events; it cannot validate unusable pointer values.
        if kind in ("m", "a"):
            try:    # P2390: a pointer counts for the 'd' rule by its number, and only with counts
                dev = int(tok[2])
                if tok[2] != str(dev):
                    raise ValueError
            except (ValueError, IndexError):
                r.fault("line %d: %r device %r is not the engine's number" % (lineno + 1, kind, tok[2:3]))
                bad_pointer = True
            else:
                try:
                    if kind == "a" or float(tok[3]) or float(tok[4]):
                        j_devs.add(dev)
                except (ValueError, IndexError):
                    j_devs.add(dev)     # unusable counts: the coordinate check below says so
            try:
                x, y = float(tok[3]), float(tok[4])
                if not (math.isfinite(x) and math.isfinite(y)):
                    raise ValueError
                noncanon += kind == "m" and (tok[3] != "%g" % x or tok[4] != "%g" % y)
            except ValueError:
                bad_pointer = True
                r.fault("line %d: %r pointer coordinates are non-numeric or "
                        "non-finite; complete input is unavailable, not an "
                        "angle accusation" % (lineno + 1, kind))
            else:
                if kind == "m":
                    mx, my = j_mx + x, j_my + y
                    if math.isfinite(mx) and math.isfinite(my):
                        j_mx, j_my = mx, my
                        j_ax += abs(x) if x != int(x) or abs(x) >= 1e6 else 0.0
                        j_ay += abs(y) if y != int(y) or abs(y) >= 1e6 else 0.0
                        j_hx += print_half(x)
                        j_hy += print_half(y)
                        j_nm += 1
                    else:
                        bad_pointer = True
                        r.fault("line %d: pointer coordinates overflow the counts "
                                "sum; complete input is unavailable" % (lineno + 1))
                else:
                    # Absolute positions are a different quantity from raw
                    # deltas; a valid absolute window remains unjoinable.
                    j_a += 1
        elif kind == "d":
            # Annotation only: consume it before the catch-all event counter.
            try:
                raw = (float(tok[2]), float(tok[3]))
            except ValueError:
                bad_observers.add("d")
                r.fault("line %d: 'd' has a non-numeric field" % (lineno + 1))
            else:
                if all(math.isfinite(value) for value in raw):
                    j_raw = raw
                else:
                    bad_observers.add("d")
                    r.fault("line %d: non-finite raw observation; counts join "
                            "unavailable, not a counts accusation" % (lineno + 1))
            continue

        if kind == "v":
            # v <dt> <dx> <dy> <flags> <pitch> <yaw>   -- engine Patch 293
            ktv, kt_pending = kt_pending, None     # P2390: this window's 'kt', turn settings and button changes
            kwin, kcv_win = kcv_win, [kcv]
            kchg, kb_changes = kb_changes, []
            xmoved, xflip_moved = xflip_moved or threaded, False
            first_window = False
            kapart, kt_apart = kt_apart, False
            wdevs, j_devs = j_devs, set()
            vprev, v_prev = v_prev, (v_prev + (clock,))[-2:]
            key_edges, x_edges = {}, 0
            try:
                if len(tok) not in (7, 9):
                    bad_observers.add("v")
                    r.fault("line %d: 'v' has %d fields, expected 7 (pre-305) "
                            "or 9" % (lineno + 1, len(tok)))
                    continue
                kp = float(tok[7]) if len(tok) == 9 else None
                ky = float(tok[8]) if len(tok) == 9 else None
                noncanon += tok[2] != "%g" % float(tok[2]) or tok[3] != "%g" % float(tok[3])
                view = (lineno + 1, float(tok[2]), float(tok[3]),
                        int(tok[4]), float(tok[5]), float(tok[6]), kp, ky, idover)
                views.append(view)  # descriptions, not comparative measurements
                if any(value is not None and not math.isfinite(value)
                       for value in view[1:3] + view[4:8]):
                    bad_observers.add("v")
                    r.fault("line %d: non-finite view observation; angle/counts "
                            "comparisons unavailable, not an angle accusation"
                            % (lineno + 1))
                elif abs(view[5]) > V_YAW_MAX:
                    # P1869: the yaw tolerance grows with |yaw| (at ~1e8, 20 deg no-count turns read clean);
                    # CL_ClampPitch keeps an honest yaw under 360. A fault, so it can never hide one (review 3).
                    bad_observers.add("v")
                    r.fault("line %d: view yaw out of range (%g); angle/counts comparisons unavailable, not an "
                            "angle accusation" % (lineno + 1, view[5]))
                # Patch 312: close the window this 'v' ends. The expected raw is
                # the 'd' record if the frame had one and the v's own delta if it
                # did not -- a missing 'd' IS the claim that they are equal.
                exp = j_raw if j_raw is not None else (view[1], view[2])
                joins.append((lineno + 1, j_mx, j_my, exp[0], exp[1],
                              view[3], j_nm, j_a, j_raw is not None, j_ax, j_ay, j_hx, j_hy))
                if ktv is not None or view[6] or view[7]:
                    kturn_chk.frame(view, ktv, kwin, kchg, clock, lir_val, kapart, vprev)
                elif kb_held is not None and not kapart:
                    kturn_chk.still(view, kb_held, kwin)
                if j_raw is not None:
                    dwins.append((lineno + 1, j_raw, (view[1], view[2]), view[3], wdevs, xflip_val, xmoved))
            except ValueError:
                bad_observers.add("v")
                r.fault("line %d: 'v' has a non-numeric field" % (lineno + 1))
            j_mx = j_my = 0.0
            j_ax = j_ay = 0.0
            j_hx = j_hy = 0.0
            j_nm = j_a = 0
            j_raw = None
            continue

        if kind == "f":
            frames += 1
            try:
                abst = _finite_clock(tok[2])
                seq = int(tok[3])
            except ValueError:
                bad_clock = True
                r.fault("line %d: 'f' has an unusable clock or non-numeric field" % (lineno + 1))
                continue
            seqs.append(seq)
            cframes.append((lineno + 1, seq, abst))
            if first_f is None:
                first_f = abst
            last_f = abst

            # THE TIME BASE, and this is the check the whole format is shaped
            # around.  The running sum of dt and the absolute on the f line are
            # written from two independent counters in the engine, so if they
            # disagree one of them is wrong.
            #
            # THE TOLERANCE DOES NOT GROW WITH THE FILE, deliberately.  The
            # writer carries its sub-microsecond truncation remainder forward
            # instead of dropping it, so the residual is bounded below one
            # microsecond however long the journal runs.  Allowing a
            # length-proportional slack here would hide exactly the class of
            # bug that made that necessary: the first build of this format drifted
            # 1.8 ms per 5500 lines and a proportional tolerance called it fine.
            if abs(abst - clock) > TIME_EPS:
                r.fault("line %d: frame says t=%.6f but the dt sum is %.6f "
                        "(off by %.6f) -- the two clocks disagree"
                        % (lineno + 1, abst, clock, abst - clock))
                # resync so one bad line does not fault every line after it
                clock = abst
        elif kind == "!":
            try:
                dropped += _native_unsigned_count(tok[2])
            except ValueError:
                bad_loss = True
                r.fault("line %d: '!' count is not a native unsigned 32-bit count" % (lineno + 1))
        elif kind == "i":
            # Patch 306. Deliberately NOT counted as an event: these reports
            # were thrown away by the backend and never became input.
            deltas = {}
            for name, token in zip(BACKEND_COUNT_FIELDS[kind], tok[2:]):
                try:
                    deltas[name] = _native_report_delta(token)
                except ValueError:
                    bad_backend_counts.add(name)
                    r.fault("line %d: 'i' %s is not a usable native non-negative count"
                            % (lineno + 1, name))
            injected += deltas.get("injected", 0)
            unenum += deltas.get("unenum", 0)
            if len(deltas) == 2:
                saw_i = True
        elif kind == "b":
            # Patch 307. NOT an event: the K_MOUSE1 it produced is journalled
            # separately as its own '+' record and is counted there. This line
            # says only that raw input could not vouch for that press.
            try:
                delta = _native_report_delta(tok[2])
            except ValueError:
                bad_backend_counts.add("legacy_presses")
                r.fault("line %d: 'b' is not a usable native non-negative count" % (lineno + 1))
            else:
                legacybtn += delta
                saw_b = True
        elif kind == "kd":
            # Patch 1576. Not an event; written with dt 0 like 'y'.
            if tok[1] != "0":
                bad_key_observer = True
                r.fault("line %d: 'kd' carries dt %s; the engine writes it with dt 0"
                        % (lineno + 1, tok[1]))
            try:
                keydropped += _native_unsigned_count(tok[2])
            except ValueError:
                bad_key_observer = True
                r.fault("line %d: 'kd' count is not a non-negative 32-bit number" % (lineno + 1))
        elif kind in ("y", "o"):
            # Patch 1424. NOT events, like 'b'. The engine writes both with dt 0
            # (an older hidcheck faults any other dt), so a nonzero one is not
            # this engine's file.
            if tok[1] != "0":
                bad_key_observer = True
                r.fault("line %d: %r carries dt %s; the engine writes it with dt 0"
                        % (lineno + 1, kind, tok[1]))
            try:
                if kind == "o":
                    obs_changes.append(_native_unsigned_count(tok[2]))
                else:
                    dk, dn = _native_unsigned_count(tok[2]), _native_unsigned_count(tok[3])
                    legacykeys += dk
                    kbdnohandle += dn
                    saw_y = True
            except ValueError:
                bad_key_observer = True
                r.fault("line %d: %r counts are not non-negative 32-bit numbers"
                        % (lineno + 1, kind))
        elif kind == "p":
            # Patch 468. NOT an event, for the reason on the 'i' branch: what
            # reached the game is journalled as 'm'/'+'/'-' on the touchpad's
            # devid; this says how many reports the window let through and how
            # many digitizer reports armed it.
            values = []
            for name, token in zip(BACKEND_COUNT_FIELDS[kind], tok[2:]):
                try:
                    value = _native_report_delta(token)      # P2152: written %i
                except ValueError:
                    value = None
                    bad_backend_counts.add(name)
                    r.fault("line %d: 'p' %s has a negative delta, a non-numeric count or one past 2147483647"
                            % (lineno + 1, name))
                values.append(value)
            dacc, ddig, drel = values
            if dacc is not None and drel is not None and drel > dacc:
                bad_backend_counts.update(("touchpad", "touchpad_releases"))
                r.fault("line %d: 'p' releases %d more reports than it accepts"
                        % (lineno + 1, drel - dacc))
                dacc = drel = None
            if dacc is not None:
                padacc += dacc
            if ddig is not None:
                padrep += ddig
            if drel is not None:
                padrel += drel
            saw_p = True
        elif kind == "po":
            # Patch 2289. Not an event, written with dt 0 like 'kd'.
            if tok[1] != "0":
                bad_padoff = True
                r.fault("line %d: 'po' carries dt %s; the engine writes it with dt 0"
                        % (lineno + 1, tok[1]))
            try:
                padoff += _native_report_delta(tok[2])
            except ValueError:
                bad_padoff = True
                r.fault("line %d: 'po' count is not a usable native non-negative count" % (lineno + 1))
        elif kind == "src":
            # Patch 2289. Not an event, written with dt 0 like 'kd'.
            if tok[1] != "0":
                bad_src = True
                r.fault("line %d: 'src' carries dt %s; the engine writes it with dt 0"
                        % (lineno + 1, tok[1]))
            try:
                vals = [_native_report_delta(t) for t in tok[2:2 + len(SRC_KINDS)]]
                frm = _native_report_delta(tok[2 + len(SRC_KINDS)])
                if frm >= 128:
                    raise ValueError("unknown source bits")
            except ValueError:
                bad_src = True
                r.fault("line %d: 'src' has an unusable count or source mask" % (lineno + 1))
            else:
                for k, v in enumerate(vals):
                    srctot[k] += v
                srcfrom |= frm
                saw_src = True
        elif kind in ("dev+", "dev-"):
            # Patch 2289. Not an event, written with dt 0. abs is when the backend
            # saw the change; the line sits where the main thread wrote it, so abs
            # may run ahead of the dt sum by up to a frame, never past 'end'.
            dp = lines[lineno].strip().split(None, 6)
            if tok[1] != "0":
                r.fault("line %d: %r carries dt %s; the engine writes it with dt 0"
                        % (lineno + 1, kind, tok[1]))
                continue
            if len(dp) < 7:
                r.fault("line %d: %r has %d fields, expected 7 (dt abs type devid count \"name\")"
                        % (lineno + 1, kind, len(dp)))
                continue
            name = dp[6]
            if len(name) >= 2 and name[0] == '"' and name[-1] == '"':
                name = name[1:-1]
            try:
                when = _finite_clock(dp[2])
                if when < 0:
                    raise ValueError("negative")
                count = _native_unsigned_count(dp[5])
            except ValueError:
                r.fault("line %d: %r has an unusable time or count" % (lineno + 1, kind))
                continue
            if not _devid(dp[4]):
                r.fault("line %d: %r devid %r is not one the engine writes ('unset' or %%u)"
                        % (lineno + 1, kind, dp[4][:24]))
                continue
            devchanges.append((lineno + 1, kind[3], when, dp[3], dp[4], count, name))
        elif kind == "dev!":
            # Patch 2289. Not an event, written with dt 0: device changes the
            # engine dropped since the last one, so the 'dev+'/'dev-' list is short.
            if tok[1] != "0":
                bad_devlost = True
                r.fault("line %d: 'dev!' carries dt %s; the engine writes it with dt 0"
                        % (lineno + 1, tok[1]))
            try:
                n = _native_unsigned_count(tok[2])     # %u
                if n == 0:
                    raise ValueError("the engine writes it only for a drop")
                devlost += n
            except ValueError:
                bad_devlost = True
                r.fault("line %d: 'dev!' count is not a usable positive count" % (lineno + 1))
        elif kind == "c":
            # Patch 310: a render-integrity cvar changed mid-journal.
            nm = tok[2]
            try:
                token = _cvar_tokens(lines[lineno].split(None, 3)[3])[0]
                val = token[0]
            except ValueError as exc:
                r.fault("line %d: malformed quoted cvar: %s" % (lineno + 1, exc))
                if nm in TURN_CVARS:
                    kcv = dict(kcv, **{nm: None})
                    if len(kcv_win) <= KT_SETTINGS_MAX and kcv not in kcv_win:
                        kcv_win.append(kcv)
                    turn_changed = True
                if nm in IDENTITY_CVARS:
                    # Unknown after this change; never reuse a stale scale/sign.
                    idover = dict(idover, **{nm: None})
                continue
            cvar_changes.append((nm, val))
            if nm in TURN_CVARS or nm == "leftisright":
                kcv = dict(kcv, **{nm: val})
                if len(kcv_win) <= KT_SETTINGS_MAX and kcv not in kcv_win:  # past the cap the frame is unchecked
                    kcv_win.append(kcv)
                turn_changed |= nm in TURN_CVARS
            if nm == "in_xflip":
                xflip_val = val
                xflip_moved = True
            elif nm == "leftisright":
                lir_val = val
            elif nm == "cl_threadedphysics" and _q_atoi_or(val, 1):
                threaded = True
            if _identity_capture_unknown(nm, token, 128):
                r.fault("line %d: %s capture unavailable at legacy boundary; "
                        "exact identity unproved" % (lineno + 1, nm))
                unavailable = r.info.setdefault("identity_capture_unavailable", [])
                if nm not in unavailable:
                    unavailable.append(nm)
                idover = dict(idover, **{nm: None})
                continue
            if nm == "sensitivityscale" and not _scope_scale(val):
                r.fault("line %d: sensitivityscale %s is not a scale the game sets" % (lineno + 1, val[:32]))
            if nm in IDENTITY_CVARS:
                idover = dict(idover, **{nm: val})    # new dict: earlier views keep theirs
        elif kind == "g":
            try:
                legacy_states.append(int(tok[2]))
            except ValueError:
                r.fault("line %d: 'g' state is not a number" % (lineno + 1))
        elif kind == "#":
            notes_seen.append(" ".join(tok[2:]))
        else:
            events += 1
            if kind == "x":
                hidden += 1
                x_edges += 1
            keynum = None
            if kind in ("+", "-"):
                # Parsed once here: the Patch 387 attribution below reads it, and
                # an int() there on a corrupt line aborted the whole sweep.  Only
                # non-Windows files read it, so only they fault on it.
                if len(tok) > 3:
                    try:
                        keynum = int(tok[3])
                    except ValueError:
                        if nonwin:
                            r.fault("line %d: %r key is not a number: %r"
                                    % (lineno + 1, kind, tok[3]))
                    else:   # P2390: the edges a 'kb' can cite (an autorepeat '+ ... 1' is not one)
                        if keynum == -1 and kind == "-":
                            releaseall = clock
                        elif kind == "-" or len(tok) < 5 or tok[4] != "1":
                            key_edges[(keynum, kind)] = key_edges.get((keynum, kind), 0) + 1
                # Patch 309. Two or three payload fields; three is current.
                if len(tok) not in (4, 5):
                    r.fault("line %d: %r has %d fields, expected 4 (pre-309) "
                            "or 5" % (lineno + 1, kind, len(tok)))
                elif len(tok) == 5:
                    try:
                        prev = int(tok[4])
                    except ValueError:
                        r.fault("line %d: %r prev is not a number"
                                % (lineno + 1, kind))
                        prev = -1
                    if prev >= 0:
                        saw_prev = True
                        if kind == "+":
                            if prev:
                                repeats += 1
                            else:
                                presses += 1
                        elif not prev:
                            orphan_rel += 1
            # Patch 303: every event kind carries its devid as the first payload
            # field, so remember which devids actually produced events. The
            # device table is only worth having if it accounts for them.
            try:
                d = int(tok[2])
            except (ValueError, IndexError):
                pass
            else:
                # Patch 387: on Linux a mouse button carries its pointer's devid
                # (Xwayland: buttons from xwayland-pointer, motion from the
                # relative one), so it is attributed as a pointer event.
                if kind == "j":
                    devids_joy[d] = devids_joy.get(d, 0) + 1
                elif nonwin and keynum in MOUSE_KEYS:
                    devids_used[d] = devids_used.get(d, 0) + 1
                elif kind in ("+", "-") and keynum in MOUSE_KEYS:
                    # Patch 468: a raw mouse button (the pad's taps, a second
                    # raw mouse's buttons) carries its pointer's devid; it is
                    # neither a keyboard identity nor a motion event.
                    devids_btn[d] = devids_btn.get(d, 0) + 1
                    if kind == "+" and keynum in PAD_BUTTONS:
                        devids_btnplus[d] = devids_btnplus.get(d, 0) + 1
                elif kind in ("+", "-", "x"):
                    devids_key[d] = devids_key.get(d, 0) + 1
                else:
                    devids_used[d] = devids_used.get(d, 0) + 1

    # ---- trailer agreement -------------------------------------------------
    if cap_seen:
        if truncated is None:
            r.note("truncation timestamp unavailable: unusable cap marker; "
                   "the byte cap is still known and capture is partial.")
        elif bad_trunc_time:
            r.note("truncation timestamp unavailable: it disagrees with the "
                   "recorded relative clock. The byte cap is still known; a "
                   "truncated journal cannot audit the run it belongs to.")
        else:
            r.info["truncated_at"] = truncated
            r.note("TRUNCATED at t=%.3f -- the journal hit in_journal_maxkb and "
                   "stops there. A truncated journal cannot audit the run it "
                   "belongs to." % truncated)

    if trailer is None:
        if end_seen:
            r.note("present 'end' trailer is unusable; closing measurements unavailable")
        else:
            r.fault("no 'end' trailer -- the journal was never closed, so the run "
                    "it belongs to has no admissible input record")
    else:
        t_abs = trailer[0]
        closing_counts = []
        for name, token in zip(("events", "frames", "dropped", "hidden"), trailer[1:5]):
            try:
                value = _native_unsigned_count(token)
            except ValueError:
                value = None
                r.fault("trailer %s count is not a native unsigned 32-bit count" % name)
                if name == "dropped":
                    bad_loss = True
            closing_counts.append(value)
            if value is not None:
                r.info[name] = value
        t_events, t_frames, t_dropped, t_hidden = closing_counts
        backend_totals = []
        for name, token in zip(("injected", "unenum", "legacy_presses", "touchpad",
                                "touchpad_digitizer_reports"), trailer[5:]):
            try:
                value = int(token)
                if value != -1:
                    value = _native_report_delta(token)
            except ValueError:
                value = None
                bad_backend_counts.add(name)
                r.fault("trailer %s is not a usable native count or backend-1 sentinel" % name)
            backend_totals.append(value)
        t_injected = backend_totals[0] if len(backend_totals) > 0 else None
        t_unenum = backend_totals[1] if len(backend_totals) > 1 else None
        t_legacybtn = backend_totals[2] if len(backend_totals) > 2 else None
        t_touchpad = backend_totals[3] if len(backend_totals) > 3 else None
        t_padreports = backend_totals[4] if len(backend_totals) > 4 else None
        for name, total, observed in (("injected", t_injected, injected),
                                      ("unenum", t_unenum, unenum),
                                      ("legacy_presses", t_legacybtn, legacybtn),
                                      ("touchpad", t_touchpad, padacc),
                                      ("touchpad_digitizer_reports", t_padreports, padrep)):
            if total is not None and total >= 0:
                if ((not cap_seen and total != observed) or total < observed):
                    bad_backend_counts.add(name)
        r.info["time"] = t_abs

        # A TRUNCATED FILE CANNOT MATCH ITS OWN TRAILER, by construction: the
        # counters keep running after the cap stops the writing, so the trailer
        # reports what HAPPENED while the body holds what FIT.  Demanding
        # equality there would fault every truncated journal for being
        # truncated, which the 'truncated' marker already says.  What must still
        # hold is the direction -- the trailer can only be ahead.
        if not cap_seen:
            if t_events is not None and t_events != events:
                r.info.pop("events", None)
                r.fault("trailer says %d events, the file has %d"
                        % (t_events, events))
            if t_frames is not None and t_frames != frames:
                r.info.pop("frames", None)
                r.fault("trailer says %d frames, the file has %d"
                        % (t_frames, frames))
        else:
            if t_events is not None and t_events < events:
                r.info.pop("events", None)
                r.fault("trailer says %d events but the file already holds %d"
                        % (t_events, events))
            if t_frames is not None and t_frames < frames:
                r.info.pop("frames", None)
                r.fault("trailer says %d frames but the file already holds %d"
                        % (t_frames, frames))
        if t_hidden is not None:
            if (not cap_seen and t_hidden != hidden) or t_hidden < hidden:
                r.info.pop("hidden", None)
                r.fault("trailer says %d hidden keys, the file has %d"
                        % (t_hidden, hidden))
        # The '!' markers report drops as they are NOTICED, and the last batch
        # can arrive after the final frame marker, so the trailer is allowed to
        # be ahead of them -- but never behind.
        if t_dropped is not None and t_dropped < dropped:
            bad_loss = True
            r.fault("trailer says %d dropped, but the '!' markers already "
                    "account for %d" % (t_dropped, dropped))
        elif t_dropped:
            r.note("%d input events were LOST by the engine's event ring during "
                   "this journal. The file is not admissible across those gaps; "
                   "the drop time is unknown by construction." % t_dropped)

        if not cap_seen and abs(t_abs - clock) > TIME_EPS:
            bad_close_time = True
            r.fault("trailer says t=%.6f but the dt sum is %.6f (off by %.6f)"
                    % (t_abs, clock, t_abs - clock))
        elif cap_seen and prefix_clock - t_abs > TIME_EPS:
            bad_close_time = True
            r.fault("trailer closes at t=%.6f before its recorded prefix at %.6f"
                    % (t_abs, prefix_clock))

        # ---- rejected reports (engine Patch 306) ---------------------------
        #
        # THREE STATES, and the middle one is the whole reason this reads the
        # way it does. A missing field means the engine predates the patch; -1
        # means the backend does not count (in_generic.c is cross-platform and
        # only in_win.c maintains these); 0 is an actual measurement. Only the
        # third supports the sentence "nothing was injected", and saying it
        # about either of the other two would be drawing the strictest possible
        # conclusion from the least possible evidence.
        # Patch 387: X11 XInput2 counts XTEST but has no unenumerated class, so
        # its trailer reads <injected> -1. The counter is process-wide and
        # monotone, so a core or Wayland table after an XI2 session carries a 0
        # that counted nothing (measured, p387wl/p387xi2 B): a count only under
        # an XInput2 table, or where 'i' records show rejections happened.
        xi_only = (nonwin and t_injected is not None and t_injected >= 0
                   and t_unenum is not None and t_unenum < 0
                   and (r.info.get("input_backend") == "X11 XInput2" or saw_i))
        if len(trailer) <= 5:
            if saw_i:
                r.fault("'i' records are present but the trailer has no "
                        "injected totals -- the file mixes two grammars")
            else:
                r.note("no injected-report counters: this journal predates "
                       "engine Patch 306, so whether synthesized input was "
                       "REJECTED during it cannot be asked of this file.")
        elif t_injected is None or t_unenum is None:
            # Present-but-unusable is not old grammar or an absent backend.
            for name, total, observed in (("injected", t_injected, injected),
                                          ("unenum", t_unenum, unenum)):
                if total is not None and total >= 0:
                    r.info[name] = total
                    if ((not cap_seen and total != observed) or total < observed):
                        r.fault("trailer %s says %d but its recorded observations hold %d"
                                % (name, total, observed))
                    elif total and name not in bad_backend_counts:
                        r.note("%d reports from the independently usable %s counter; "
                               "the other closing field is unavailable, so a shared "
                               "backend cause cannot be inferred." % (total, name))
        elif xi_only:
            r.info["injected"] = t_injected
            r.info["unenum"] = "not counted by this backend"
            if unenum:
                r.fault("'i' records carry %d unenumerated reports although the "
                        "trailer says this backend does not count them" % unenum)
            if not cap_seen and t_injected != injected:
                r.fault("trailer says %d injected reports, the 'i' records "
                        "account for %d" % (t_injected, injected))
            elif cap_seen and t_injected < injected:
                r.fault("trailer says %d injected reports but the 'i' records "
                        "already hold %d" % (t_injected, injected))
            if t_injected and "injected" not in bad_backend_counts:
                r.note("%d core XTEST reports (synthesized input: xdotool, "
                       "x11vnc, Barrier/Synergy/Input Leap, XKB MouseKeys) "
                       "arrived while the pointer was grabbed. A client before "
                       "Patch 2289 rejected them; since then they reach the game "
                       "as the engine's pointer rule allows. Review, never "
                       "auto-reject." % t_injected)
        elif t_injected < 0 or t_unenum < 0:
            r.note("the input backend does not count rejected reports "
                   "(injected=%d unenum=%d); this is not Windows raw input, "
                   "and no claim either way can be made." % (t_injected, t_unenum))
            if saw_i:
                r.fault("'i' records are present although the trailer says "
                        "the backend does not count them")
        else:
            r.info["injected"] = t_injected
            r.info["unenum"] = t_unenum

            # Two independent statements of one quantity, so an edit has to be
            # made consistently in two places. Exempted on a truncated file for
            # the same reason as events/frames above: the counters keep running
            # after the writing stops, so the trailer can only be AHEAD.
            if not cap_seen:
                if t_injected != injected:
                    r.fault("trailer says %d injected reports, the 'i' records "
                            "account for %d" % (t_injected, injected))
                if t_unenum != unenum:
                    r.fault("trailer says %d unenumerated reports, the 'i' "
                            "records account for %d" % (t_unenum, unenum))
            else:
                if t_injected < injected or t_unenum < unenum:
                    r.fault("trailer says %d/%d rejected reports but the 'i' "
                            "records already hold %d/%d"
                            % (t_injected, t_unenum, injected, unenum))

            # A NOTE, NEVER A FAULT, and the distinction is the point.
            #
            # A non-zero count means synthesized input was REJECTED -- these
            # reports never reached the view, which is exactly why they were
            # countable. It is evidence of an attempt that FAILED, and it can
            # also be produced by software the player did not choose to run:
            # remote-desktop and accessibility tools, screen sharing, some
            # tablet and macro drivers, and a laptop's own touchpad utility all
            # synthesize input legitimately. Auto-rejecting a run on this would
            # accuse a named person over their screen reader.
            if t_injected and "injected" not in bad_backend_counts:
                r.note("%d synthesized input reports (no device handle) were "
                       "REJECTED by raw input during this journal (since Patch "
                       "2289 their motion only: buttons and wheel are taken and "
                       "counted in 'src'). The refused part did NOT reach the "
                       "view. This has innocent causes (remote desktop, "
                       "accessibility and screen-sharing tools all synthesize "
                       "input) -- review, never auto-reject." % t_injected)
            if t_unenum and "unenum" not in bad_backend_counts:
                r.note("%d reports came from a real device that raw input "
                       "refused -- an RDP device excluded by in_rawinput_rdp, or "
                       "(on a client before Patch 2289, which adds a device that "
                       "arrives later) a mouse plugged in after startup. That "
                       "device's motion went nowhere, which is a usability bug "
                       "and not a cheating signal." % t_unenum)

        # ---- the legacy click path (engine Patch 307) ----------------------
        #
        # Two different facts, kept apart on purpose:
        #   'b' / t_legacybtn -- presses raw input could NOT corroborate, which
        #                        DID reach the game. Unlike 'i', these were acted on.
        #   header nolegacylive + 'g' -- whether the legacy path was even open,
        #                        and WHEN. The setting is grab-scoped, so this is
        #                        not constant over a run and a single value at
        #                        `begin` cannot describe it.
        if t_legacybtn is None:
            if saw_b and "legacy_presses" not in bad_backend_counts:
                r.fault("'b' records are present but the trailer has no "
                        "legacy-button total -- the file mixes two grammars")
        elif t_legacybtn < 0:
            if saw_b:
                r.fault("'b' records are present although the trailer says "
                        "the backend does not count them")
        else:
            r.info["legacy_presses"] = t_legacybtn
            if not cap_seen and t_legacybtn != legacybtn:
                r.fault("trailer says %d uncorroborated legacy presses, the "
                        "'b' records account for %d" % (t_legacybtn, legacybtn))
            elif cap_seen and t_legacybtn < legacybtn:
                r.fault("trailer says %d uncorroborated legacy presses but the "
                        "'b' records already hold %d" % (t_legacybtn, legacybtn))

            # A NOTE. The engine genuinely cannot name the cause here: a Windows
            # precision touchpad is a HID digitizer with no raw button reports
            # at all, so on such a machine EVERY honest click lands in this
            # count. The Patch 303 device table is what separates the two, and
            # that is a judgement for a reviewer holding both, not for this tool.
            if t_legacybtn and "legacy_presses" not in bad_backend_counts:
                pad_cvar = next((v for (n, v, dfl) in inputcvars
                                 if n == "in_rawinput_touchpad"), None)
                # the state over the whole journal: the opening value, then
                # every 'c' record that set it.  A set-and-set-back to the
                # same state is not a change of state.
                pad_states = set()
                for v in [pad_cvar] + [v for n, v in cvar_changes
                                       if n == "in_rawinput_touchpad"]:
                    if v in (None, "-"):
                        pad_states.add("off")
                    else:
                        # the engine gates on the cvar's integer value, so
                        # "0.0" and a non-number are off like "0"
                        pad_states.add("off" if q_atoi(v) == 0 else "on")
                try:
                    pads_bound = int(head.get("rawpads", "-1"))
                except ValueError:
                    pads_bound = -1
                if t_touchpad is not None and pads_bound > 0 and "on" in pad_states:
                    # Patch 468: on this build a precision touchpad's own taps
                    # arrive through raw input (accepted inside its window) and
                    # are deduped like any raw press, so the pad no longer
                    # explains this count -- unless the acceptance was turned
                    # off mid-journal, which the 'c' records say.
                    if "off" in pad_states:
                        why = ("A precision touchpad explains only presses made "
                               "while in_rawinput_touchpad was off (it changed "
                               "mid-journal, see the 'c' records; Patch 468); a "
                               "non-RIM_TYPEMOUSE pointer with no raw button "
                               "reports is innocent; otherwise this is the shape of "
                               "an injected click.")
                    else:
                        why = ("Innocent on a non-RIM_TYPEMOUSE pointer with no raw "
                               "button reports; a precision touchpad is NOT one on "
                               "this build (its taps are raw presses on the touchpad "
                               "devid, Patch 468); otherwise this is the shape of an "
                               "injected click.")
                else:
                    why = ("Innocent on a machine with a precision touchpad or a "
                           "non-RIM_TYPEMOUSE pointer (no raw button reports exist "
                           "for those); otherwise this is the shape of an injected "
                           "click.")
                r.note("%d mouse press(es) were accepted although raw input "
                       "was live and could not corroborate them. These DID "
                       "reach the game. %s Check the device table above "
                       "before concluding anything." % (t_legacybtn, why))

        # ---- the legacy key path (engine Patch 1424) -----------------------
        # A whole-journal count needs kbdobserve 1 at begin AND no 'o' record:
        # each 'o' marks observation stopping or restarting. Anything else is a
        # partial or absent measurement and says so -- 0 and -1 never read as a
        # measured zero. Absent key and no records: a pre-1424 file, silent.
        try:
            kbdobserve = int(head["kbdobserve"]) if "kbdobserve" in head else None
        except ValueError:
            kbdobserve = None
            r.note("kbdobserve %r is not a number" % head["kbdobserve"])
        if kbdobserve is not None:
            r.info["kbdobserve"] = kbdobserve
        if obs_changes:
            r.info["kbdobserve_changes"] = len(obs_changes)
        try:
            kbds_bound = int(head.get("rawkbds", "-1"))
        except ValueError:
            kbds_bound = -1
        if bad_key_observer:
            r.info["legacy_keys_partial"] = True
            r.note("keyboard observation unavailable: an unusable state/count record "
                   "cannot establish whole-journal coverage or a measured zero; "
                   "independent angle/count checks are separate.")
        elif kbdobserve == 1 and not obs_changes:
            r.info["legacy_keys"] = legacykeys
            r.info["kbd_nohandle"] = kbdnohandle
            if cap_seen:
                r.info["legacy_keys_partial"] = True    # no trailer total: a floor
        elif kbdobserve is None:
            if saw_y or obs_changes:
                r.note("'y'/'o' records but no kbdobserve header key -- the "
                       "engine never writes this; the key counts are unanchored")
            elif not nonwin:
                r.note("this file predates the keyboard-observation check (engine "
                       "Patch 1424); whether a keystroke was injected cannot be "
                       "asked of it -- absent is not a measured zero")
        elif kbdobserve == 1 or 1 in obs_changes:
            r.info["legacy_keys_partial"] = True
            r.note("keys were checked for only part of this journal (kbdobserve "
                   "%d at begin, %d change(s) after: %s); the key counts cover "
                   "only the observed spans" % (kbdobserve, len(obs_changes),
                   " ".join(str(s) for s in obs_changes)))
        elif kbds_bound > 0:
            r.note("kbdobserve %d -- legacy keys were not checked. rawkbds %d "
                   "counts enumerated/bound keyboards and does not prove successful "
                   "registration. Patch 306's 'i' counts handle-less key reports "
                   "only while raw-keyboard input is registered; this header "
                   "cannot establish that coverage." % (kbdobserve, kbds_bound))
        elif nonwin:
            r.note("kbdobserve %d -- this input backend does not check legacy "
                   "keys" % kbdobserve)
        else:
            r.note("kbdobserve %d -- legacy keys were not checked against raw "
                   "input, so an injected keystroke cannot be seen in this file"
                   % kbdobserve)
        if keydropped and not bad_key_observer:
            r.info["keys_dropped"] = keydropped
            r.note("%d key press(es) other programs sent were dropped by in_keyguard and "
                   "never reached the game (Patch 1576)." % keydropped)
        if legacykeys and not bad_key_observer:
            if kbdnohandle:
                shape = ("%d handle-less keyboard report(s) arrived beside them, "
                         "which is what SendInput leaves" % kbdnohandle)
            else:
                shape = ("no handle-less keyboard report arrived, so these came "
                         "from a posted message or a system-generated key")
            r.note("%d key press(es) reached the engine although no keyboard "
                   "device reported them (a remote-desktop or virtual keyboard "
                   "driver counts as one); %s. Innocent sources include "
                   "on-screen keyboards, key remappers, controller-to-key tools, "
                   "AltGr's synthesized Ctrl, and alt-tabbing back onto a held "
                   "key; otherwise this is the shape of an injected keystroke. A "
                   "NOTE, never a verdict." % (legacykeys, shape))
        elif kbdnohandle and not bad_key_observer:
            r.note("%d handle-less keyboard report(s) arrived, but every legacy "
                   "key press was vouched for by a keyboard device -- the "
                   "synthesized keys did not reach this window as presses"
                   % kbdnohandle)

        # Patch 468: handle-less reports ACCEPTED because a Windows precision
        # touchpad had reported contact inside the engine's window (the OS
        # synthesises a touchpad's cursor motion and clicks with no device
        # handle, which Patch 306 otherwise rejects). The window is a presence
        # test -- it cannot tell the pad's own reports from synthesised ones
        # timed while a finger rests on the pad -- so nothing here is a
        # verdict. -1: the backend does not count; absent: the file predates
        # the field. Three statements of one quantity: the trailer, the 'p'
        # records, and the motion events on the touchpad's devid (a lower
        # bound: a tap's button report, a wheel report and a report delivered
        # while the mouse was free are accepted but produce no 'm').  The
        # released count is the one rule that admits a report outside the
        # window.  It is at most the accepted DOWN reports since the process
        # began, which the file cannot count (a press under a menu is an 'x',
        # one made unfocused or before the journal began is nothing), so it is
        # compared with the journalled presses and SAID, never faulted.
        pad_ids = [d[1] for d in devmaps
                   if d[0] == "touchpad" and _digits(d[1])]
        pad_events = sum(devids_used.get(int(i), 0) for i in pad_ids)
        pad_presses = sum(devids_btnplus.get(int(i), 0) for i in pad_ids)
        if t_touchpad is None:
            if saw_p and "touchpad" not in bad_backend_counts:
                r.fault("'p' records are present but the trailer has no "
                        "touchpad totals -- the file mixes two grammars")
            if "touchpad" in bad_backend_counts:
                if t_padreports is not None and t_padreports >= 0:
                    r.info["touchpad_digitizer_reports"] = t_padreports
                    if ((not cap_seen and t_padreports != padrep) or t_padreports < padrep):
                        r.fault("trailer digitizer total says %d but 'p' observations hold %d"
                                % (t_padreports, padrep))
        elif t_touchpad < 0:
            if saw_p:
                r.fault("'p' records are present although the trailer says "
                        "the backend does not count touchpad reports")
        else:
            r.info["touchpad"] = t_touchpad
            if t_padreports is not None and t_padreports >= 0:
                r.info["touchpad_digitizer_reports"] = t_padreports
            elif padrep and "touchpad_digitizer_reports" not in bad_backend_counts:
                r.fault("'p' records carry %d digitizer reports although the "
                        "trailer says the backend does not count them" % padrep)
            pads = [d for d in devs + devmaps if d[0] == "touchpad"]
            if t_touchpad and not pads:
                r.fault("trailer says %d handle-less reports were accepted as "
                        "touchpad input but no touchpad is in the device "
                        "table -- the file is not describing its own hardware"
                        % t_touchpad)
            if not cap_seen:
                if t_touchpad != padacc:
                    r.fault("trailer says %d touchpad reports accepted, the 'p' "
                            "records account for %d" % (t_touchpad, padacc))
                if (t_padreports is not None and t_padreports >= 0
                        and t_padreports != padrep):
                    r.fault("trailer says %d digitizer reports, the 'p' records "
                            "account for %d" % (t_padreports, padrep))
            else:
                if t_touchpad < padacc:
                    r.fault("trailer says %d touchpad reports accepted but the "
                            "'p' records already hold %d" % (t_touchpad, padacc))
                if (t_padreports is not None and t_padreports >= 0
                        and t_padreports < padrep):
                    r.fault("trailer says %d digitizer reports but the 'p' "
                            "records already hold %d" % (t_padreports, padrep))
            if padrel and "touchpad_releases" not in bad_backend_counts:
                r.info["touchpad_releases"] = padrel
                if padrel > pad_presses:
                    r.note("%d report(s) were accepted as releases outside the "
                           "window against %d journalled press(es) on the touchpad "
                           "devid. A press made under a menu or the console is an "
                           "'x' record, one made unfocused or before this journal "
                           "began is nothing, so the file cannot count them all; a "
                           "release-admitted report carries no motion and presses "
                           "nothing, so the gap is a thing to look at, not a "
                           "finding." % (padrel, pad_presses))
            if pad_events > t_touchpad:
                r.fault("%d pointer events carry the touchpad's devid but the "
                        "trailer says only %d handle-less reports were accepted"
                        % (pad_events, t_touchpad))
            if t_touchpad and "touchpad" not in bad_backend_counts:
                r.info["touchpad_events"] = pad_events
                r.note("%d handle-less mouse reports were ACCEPTED as "
                       "precision-touchpad input (a digitizer report preceded "
                       "each inside the engine's window, or it released a button "
                       "the pad had pressed; %d motion events on the touchpad's "
                       "devid). Not a REJECTED injection -- while "
                       "a finger is on the pad the window cannot tell the pad's "
                       "reports from synthesised ones, so read this beside the "
                       "device table and the turn statistics, never alone."
                       % (t_touchpad, pad_events))
        if "rawpads" in head:
            try:
                pads_hdr = int(head["rawpads"])
            except ValueError:
                pads_hdr = -1
            pads_tbl = len([d for d in devs if d[0] == "touchpad"])
            if pads_hdr >= 0 and pads_hdr != pads_tbl:
                r.note("header says rawpads %d (bound) but the opening device "
                       "table lists %d touchpad(s) (enumerated) -- the digitizer "
                       "registration failed or the device set changed, and "
                       "handle-less reports were rejected as injected meanwhile."
                       % (pads_hdr, pads_tbl))

        if "nolegacylive" in head:
            try:
                live0 = int(head["nolegacylive"])
            except ValueError:
                live0 = None
            if live0 is not None:
                states = [live0] + legacy_states
                r.info["nolegacy_at_start"] = live0
                if legacy_states:
                    r.info["nolegacy_changes"] = len(legacy_states)
                # "Was the legacy click path open at any point" is the question
                # that matters, and only the union of the header and the 'g'
                # records answers it. A run that was protected throughout is the
                # only one that may be described that way.
                if all(st == 1 for st in states):
                    r.info["legacy_path"] = "suppressed for the whole journal"
                elif any(st == 1 for st in states):
                    r.note("the legacy mouse path was open for part of this "
                           "journal (%d state change(s) recorded). "
                           "in_rawinput_nolegacy is grab-scoped, so anything "
                           "that ungrabs the mouse reopens it; an injected "
                           "click landing in one of those spans would be "
                           "accepted." % len(legacy_states))
                elif nonwin and live0 < 0 and not legacy_states:
                    # Patch 387: no Windows legacy path. Only XInput2 with the
                    # pointer grabbed rejects (core XTEST) clicks; ungrabbed,
                    # core/DGA and Wayland accept them.
                    if r.info.get("input_backend") == "X11 XInput2":
                        r.info["legacy_path"] = (
                            "not a Windows path -- core XTEST clicks are "
                            "blocked only while the pointer is grabbed under "
                            "XInput2; ungrabbed (menus, console, "
                            "in_windowed_mouse 0) they are accepted")
                    else:
                        r.info["legacy_path"] = (
                            "open -- this backend does not block injected "
                            "clicks (clicks are blocked only while the pointer "
                            "is grabbed under XInput2)")
                else:
                    r.info["legacy_path"] = ("open -- injected clicks are not "
                                             "blocked in this session")
        elif t_legacybtn is not None:
            r.note("no nolegacylive key: this journal predates engine Patch "
                   "307's header, so whether the legacy click path was open "
                   "cannot be read from it.")

    # ---- render integrity (engine Patch 310) -------------------------------
    #
    # These settings change what the player could SEE. r_fog_progless 0 restores
    # the pre-266 behaviour in which program-less surfaces take no distance fog,
    # which on a fogged map means seeing through it across much of the world --
    # and it is CVAR_ARCHIVE, not CVAR_CHEAT, so nothing gates it. r_fullbright
    # and r_drawflat carry no flags at all.
    #
    # REPORTED, NEVER FAULTED. This tool records what a run was played with; a
    # ranked GATE is a policy decision made elsewhere, with a client-cvar
    # channel that does not exist yet. Faulting here would be this tool deciding
    # the rules on its own.
    if rendercvars:
        nondefault = [(n, v, d) for (n, v, d) in rendercvars
                      if d != "-" and v != d]
        r.info["render_cvars"] = "%d recorded, %d not at default" % (
            len(rendercvars), len(nondefault))
        for n, v, d in nondefault:
            r.info["render[%s]" % n] = "%s (default %s)" % (v, d)
            r.note("%s is %s, not its default %s -- this changes what the "
                   "player could see. Recorded, not judged." % (n, v, d))
        missing = [n for (n, v, d) in rendercvars if d == "-"]
        if missing:
            # `-` is "no such cvar in that build", which is NOT the same as 0
            # and must not be read as one.
            r.note("%d render cvar(s) do not exist in the build that wrote this "
                   "file (%s) -- no value can be read for them either way."
                   % (len(missing), ", ".join(missing)))
    else:
        r.note("no render-integrity table: this journal predates engine Patch "
               "310, so what the player could SEE -- fog, fullbright, vis -- "
               "is not recorded and cannot be asked of this file.")

    # Patch 312: the same treatment for the cvars that change what the counts
    # BECOME. in_xflip is the one that forced this table to exist -- it negates
    # mx upstream of both journal taps, so with it set every frame reads
    # sum(m).dx == -v.dx while dy is untouched, and before 312 nothing in the
    # file said so. An honest player was indistinguishable from a sign-flipping
    # hook, which is the Patch 305 failure mode exactly.
    if inputcvars:
        nondefault = [(n, v, d) for (n, v, d) in inputcvars
                      if d != "-" and v != d]
        r.info["input_cvars"] = "%d recorded, %d not at default" % (
            len(inputcvars), len(nondefault))
        for n, v, d in nondefault:
            r.info["input[%s]" % n] = "%s (default %s)" % (v, d)
            if n == "in_keyguard":
                r.note("in_keyguard is %s, not its default %s -- keys other programs "
                       "sent were not dropped. Recorded, not judged." % (v, d))
                continue
            r.note("%s is %s, not its default %s -- this changes what the "
                   "player's counts become. Recorded, not judged." % (n, v, d))
        missing = [n for (n, v, d) in inputcvars if d == "-"]
        if missing:
            r.note("%d input cvar(s) do not exist in the build that wrote this "
                   "file (%s) -- no value can be read for them either way."
                   % (len(missing), ", ".join(missing)))
    else:
        r.note("no input-pipeline table: this journal predates engine Patch "
               "312, so in_xflip and leftisright -- either of which silently "
               "inverts a sign the checks depend on -- cannot be asked of this "
               "file.")

    if cvar_changes:
        # THE POINT OF TRACKING modifiedcount RATHER THAN THE VALUE. A cvar set
        # and set back leaves the header and the final state identical, so a
        # reader comparing start against end concludes nothing happened. These
        # records say it did, and when.
        r.info["render_changes"] = len(cvar_changes)
        seen = {}
        for n, v in cvar_changes:
            seen.setdefault(n, []).append(v)
        for n, vals in sorted(seen.items()):
            r.note("%s was changed DURING this journal (%s). A run is not "
                   "described by its opening settings if they did not hold."
                   % (n, " -> ".join(vals)))

    # ---- key presses vs auto-repeat (engine Patch 309) ---------------------
    #
    # WHY THIS MATTERS MORE THAN IT LOOKS.  Before Patch 309 a '+' meant "a
    # key-down was dispatched", and OS auto-repeat dispatches one every ~30ms
    # for as long as a key is held.  Measured on a clean bhop_eazy PB: 326 downs
    # against 130 releases, and on the two turn keys alone 144 downs against 15
    # releases -- 89.6% of the turn-key press records described presses that
    # never happened.  The shape that invents (a fast, perfectly even train) is
    # the shape a scripted turn has, so the record was manufacturing the
    # signature it exists to look for.
    if saw_prev:
        r.info["key_presses"] = presses
        r.info["key_repeats"] = repeats
        if presses + repeats:
            r.info["key_repeat_pct"] = 100.0 * repeats / (presses + repeats)
        if orphan_rel:
            # A release whose key was not down.  Ordinary after a focus change:
            # the engine's scancode -1 'release everything' sweep clears the
            # state, and any key still physically held then reports its own
            # release as an orphan.  Worth surfacing, never a fault.
            r.info["orphan_releases"] = orphan_rel
            r.note("%d release(s) for a key that was not down. Expected after "
                   "a focus change (the release-everything sweep clears the "
                   "state while a key is still physically held); otherwise it "
                   "means a press went missing from this record." % orphan_rel)
    elif any(k in head for k in HEAD_P293):
        if r.info.get("rawkbd_legacy"):
            r.note("no press/repeat column: this journal predates engine Patch "
                   "309 AND rawkbd is 0, so its keys came from the legacy "
                   "WM_KEYDOWN path, which AUTO-REPEATS. The '+' records are a "
                   "MIXTURE of real presses and repeats at the OS repeat rate, "
                   "cannot be counted as presses, and must not be paired with "
                   "the '-' records naively.")
        else:
            r.note("no press/repeat column: this journal predates engine Patch "
                   "309, so its '+' records cannot be separated from any OS "
                   "auto-repeat and cannot be counted as presses.")
    r.info.pop("rawkbd_legacy", None)

    # ---- devices (engine Patch 303) ----------------------------------------
    #
    if devids_joy:
        r.info["joystick_axis_events"] = sum(devids_joy.values())

    # Patch 1577: modules from outside the game's and Windows' folders. Overlays, capture tools
    # and security software load them too, and any tool can rename itself, so this is a list.
    if "modules" in head:
        try:
            nmods = int(head["modules"])
        except ValueError:
            nmods = None
            r.note("modules %r is not a number" % head["modules"])
        if nmods is not None and nmods < 0:
            r.info["modules"] = "the engine could not list them"
        elif nmods is not None:
            if nmods != len(modules):
                r.note("the header counts %d outside module(s) but names %d" % (nmods, len(modules)))
            r.info["modules"] = "%d from outside the game and Windows folders at the start, %d loaded during" % (
                len(modules), len(modules_late))
            for idx, (cls, name) in enumerate(modules + modules_late):
                r.info["module[%d]" % idx] = "%-7s %s%s" % (cls, name, "  (loaded during)" if idx >= len(modules) else "")
            if modules or modules_late:
                r.note("%d module(s) were loaded from outside the game's and Windows' folders (%s). Overlays, "
                       "recorders and security software do this too; recorded, not judged."
                       % (len(modules) + len(modules_late),
                          ", ".join(n for _c, n in (modules + modules_late)[:8]) +
                          (", ..." if len(modules) + len(modules_late) > 8 else "")))
    elif modules or modules_late:
        r.note("module lines without the header's `modules` count")
    if bad_modules:
        r.note("a malformed module line was skipped")

    # Patch 1586: what the hook scans saw. Overlays, security software and Windows patch too: listed, not judged.
    if hooks_sum is not None:
        found, codebytes, funcs, slots, regions, kib, dbg, scans, unread, unlisted, inflight = hooks_sum
        patches = [h for h in hooks if h[0] not in ("draw", "noread")]
        draws = [h for h in hooks if h[0] == "draw"]
        noreads = [h for h in hooks if h[0] == "noread"]
        if scans <= 0:
            r.info["hooks"] = "no scan finished while the journal was open"
            secs = None
            for line in reversed(lines):
                if line.startswith("end "):
                    try:
                        secs = float(line.split()[2])
                    except (IndexError, ValueError):
                        pass
                    break
            if inflight:
                r.note("a hook scan was under way when the journal ended")
            elif secs is not None and secs < 3.0:
                r.note("the journal ended (%.1f s) before its first hook scan (due 0.5-2.5 s in)" % secs)
            else:
                r.note("no hook scan finished during the journal although one was due (its thread was held up "
                       "or stopped)")
        else:
            if len(patches) + len(draws) > found or (found > len(patches) + len(draws) and len(hooks) < HOOK_LINES):
                r.note("the hook summary counts %d finding(s) but names %d" % (found, len(patches) + len(draws)))
            r.info["hooks"] = "%d found over %d scan(s); %s; the last scan: exe code %s, %d function(s) and %d " \
                "slot(s) checked, %d unbacked executable region(s) of %d KiB, %d unlisted executable image(s)" % (
                    found, scans,
                    ", ".join(w for b, w in ((1, "debugger flag set"), (2, "hardware breakpoints armed"),
                                             (4, "some debug registers not readable")) if dbg & b)
                    or "no debugger seen",
                    "not compared" if codebytes < 0 else "%d bytes compared" % codebytes,
                    funcs, slots, regions, kib, unlisted)
        for idx, (kd, site, cls, owner, hops) in enumerate(hooks):
            r.info["hook[%d]" % idx] = "%-7s %s -> %s %s (%d hop(s))" % (kd, site, cls, owner, hops)
        for what, why in hookskips:
            r.info["hookskip[%s]" % what] = why
        if patches:
            r.note("%d patch(es) or redirect(s) in the game's code, input functions or import slots (%s%s). "
                   "Overlays, security software, IMEs, accessibility tools, mods and Windows itself do this too "
                   "('windows': a file under the Windows folder; 'unbacked': memory no file backs, where overlay "
                   "and security-software trampolines also end); recorded, not judged." % (
                       max(len(patches), found - len(draws)),
                       ", ".join("%s %s -> %s %s" % (kd, site, cls, owner) for kd, site, cls, owner, _h in patches[:8]),
                       ", ..." if max(len(patches), found - len(draws)) > 8 else ""))
        if draws:
            r.note("the draw function(s) %s are hooked (overlays and recorders do this)"
                   % ", ".join("%s -> %s" % (site, owner if owner != "-" else cls) for _k, site, cls, owner, _h in draws))
        if noreads or unread > 0:
            r.note("the hook scan could not read %d place(s) (%s)" % (
                max(unread, len(noreads)), ", ".join(site for _k, site, _c, _o, _h in noreads[:4]) or "not named"))
        if hookskips:
            why = {"stale": "the file on disk is not the one loaded: an update awaiting a restart, or Wine",
                   "emulated": "x64 on ARM64 Windows, whose system DLLs are rewritten as they load",
                   "noheader": "the loaded image has no PE header", "imports": "its import table could not be read",
                   "exports": "its export directory is not readable, so the slots importing from it were not checked",
                   "unreadable": "the file could not be read", "malformed": "the file could not be parsed"}
            r.note("the hook scan could not check %s" % "; ".join(
                "%s (%s)" % (what, why.get(reason, reason)) for what, reason in hookskips))
        if dbg & 1:
            r.note("a debugger was attached during the journal")
        if dbg & 2:
            r.note("hardware breakpoints were armed on a game thread during the journal (a debugger; Windows "
                   "Exploit Protection's export filtering and anti-exploit products also arm them; or a tool "
                   "that changes no bytes)")
        if dbg & 4:
            r.note("some game thread's debug registers could not be read")
    elif hooks or hookskips:
        r.note("hook lines without the `hooks` summary")
    elif "hookscan" in head:
        r.note("the journal announced a hook scan but carries no summary (a journal near its size cap drops "
               "the block whole)")
    # Patch 1594: key timing against the keyboard's own reports.  Whole-journal only as P1424's counts are.
    try:
        kt_obs = int(head["kbdobserve"]) if "kbdobserve" in head else None
    except ValueError:
        kt_obs = None
    kt_whole = not bad_key_observer and kt_obs == 1 and not obs_changes
    if keytimes is not None:
        presses, releases, alone, extra = keytimes
        span = "" if kt_whole else "PARTIAL (the keyboard was observed for part of this journal): "

        def spread(b):
            return ", ".join("%d at %s ms" % (n, KEYTIME_BINS[i]) for i, n in enumerate(b) if n)
        r.info["keytimes_raw"] = " ".join(str(x) for x in presses + releases + [alone] + extra)
        if not sum(presses) and not sum(releases):
            r.info["keytimes"] = span + "no keystroke paired with a keyboard report: the timing measured nothing" \
                + ("; releases alone %d" % alone if alone else "")
        else:
            r.info["keytimes"] = span + "presses matched %d (%s); releases matched %d (%s); releases alone %d" % (
                sum(presses), spread(presses), sum(releases), spread(releases), alone)
            if len(extra) >= 2:
                r.info["keytimes"] += "; legacy message first in %d press(es), %d release(s)" % (extra[0], extra[1])
        if len(extra) >= 3:
            r.info["keytimes_rawalone"] = extra[2]
        late_p, late_r = sum(presses[3:]), sum(releases[3:])
        if late_p or late_r:
            r.note("%s%d key press(es) and %d release(s) arrived 2 ms or more apart from the keyboard's own report "
                   "of the same key (recorded, never a verdict; real-keyboard gaps are being calibrated)"
                   % (span, late_p, late_r))
        if alone:
            r.note("%s%d key release(s) arrived with no release reported by a keyboard (Windows' own synthesized "
                   "keys, on-screen keyboards, controller-to-key and remapping tools, and remote play do this; "
                   "recorded, never a verdict)" % (span, alone))
    elif "keytiming" in head and kt_whole and not cap_seen:
        r.note("the journal promised key timing but carries no keytimes line (the journal was near its size cap)")
    if bad_keytimes:
        r.note("a malformed keytimes line was skipped")
    if bad_hooks:
        r.note("a malformed hook line was skipped")

    # A pre-303 file has no tables at all.  That is reported and never faulted:
    # the question simply cannot be asked of those files, and "absent" must not
    # be allowed to read as "no devices found".
    if not devs and not devmaps:
        r.info["devices"] = "not recorded (pre-303 journal)"
    else:
        real = [d for d in devs
                if d[2] not in PSEUDO_DEVICES and d[0] not in PSEUDO_TYPES]
        # Broken down by type rather than totalled as "physical", because this
        # tool cannot tell a plugged-in controller from an empty XInput slot --
        # the backend enumerates xi0..xi3 either way. Counting those as physical
        # hardware would be asserting something the file does not say.
        bytype = {}
        for dtype, _did, _name in real:
            bytype[dtype] = bytype.get(dtype, 0) + 1
        r.info["devices"] = "%d enumerated: %s (+%d pseudo)" % (
            len(devs),
            ", ".join("%d %s" % (n, t) for t, n in sorted(bytype.items())) or "none",
            len(devs) - len(real))
        # Indexed by POSITION, not by (type, devid).  Keying on the devid would
        # collapse every device that still reads `unset` onto one entry and show
        # a two-mouse machine as having one -- which is the same "a dict keeps
        # only the last one" mistake the `dev` lines are kept in a list to avoid.
        for idx, (dtype, did, name) in enumerate(real):
            r.info["device[%d]" % idx] = "%-8s devid %-5s %s" % (dtype, did, name)

        # Native allocators are per namespace: keyboard0, mouse0 and joy0
        # coexist. Conflicts matter only within the actual event namespace.
        claimed = {}
        for dtype, did, name in devmaps:
            if did in ("-", "unset"):
                continue
            namespace = _device_namespace(dtype)
            key = (namespace, did)
            if key in claimed and claimed[key] != name:
                r.fault("devid %s is claimed by two devices in the %s namespace "
                        "(%r and %r) -- those events cannot be uniquely attributed"
                        % (did, namespace, claimed[key], name))
            claimed[key] = name

        # THE CHECK THE TABLE EXISTS FOR: an event carrying a devid that no
        # device accounts for.  A NOTE and not a fault -- a device unplugged
        # mid-run legitimately leaves its events behind with nothing left to
        # enumerate, and that is a fact about the run rather than a forgery.
        #
        # POINTER DEVICES ONLY, and that restriction fixes a false positive this
        # check had from the day it was written.  On the legacy keyboard path --
        # in_rawinput_keyboard 0, the SHIPPED DEFAULT -- every key event is
        # dispatched with a HARDCODED devid 0 (gl_vidnt.c passes the literal),
        # while the enumerated system keyboard is written `-`, meaning "cannot
        # carry a devid at all".  So devid 0 is used by every keystroke and
        # claimed by no keyboard, and this check would report the player's own
        # keyboard as hardware the file cannot account for.
        #
        # The other half is worse and silent: when a mouse HAS been allocated
        # devid 0 -- the common case, it is the first one handed out -- the
        # table positively asserts that devid 0 is that mouse, and every
        # keystroke in the file then reads as having come from it.  Nothing
        # warned about that because nothing looked.
        #
        # The saving grace is that the RECORD KIND already separates them: a
        # '+'/'-'/'x' is a key and an 'm'/'a'/'j' is a pointer, whatever devid
        # they share.  So attribution is still possible per kind, and the fix is
        # to stop asking the pointer question about keyboard events.
        # Patch 387: a Wayland seat is written `mouse - "wayland..."` (it cannot
        # be remapped) and sends every pointer event as devid 0.
        wl_seat = nonwin and any(t == "mouse" and did == "-" and n.startswith("wayland")
                                 for t, did, n in devs + devmaps)
        if wl_seat and 0 in devids_used:
            r.info["pointer_attribution"] = ("one merged Wayland seat -- every "
                                             "pointer event carries devid 0")
        # Patch 468: raw mouse buttons are pointer events too.  devid 0 among
        # them is left out: the legacy click path dispatches sysmouse's
        # constant 0, which names no device -- the keyboard side's rule.
        pointer_counts = dict(devids_used)
        for did, n in devids_btn.items():
            if did != 0:
                pointer_counts[did] = pointer_counts.get(did, 0) + n
        for did, n in sorted(pointer_counts.items()):
            if wl_seat and did == 0:
                continue
            if ("pointer", str(did)) not in claimed:
                r.note("devid %d produced %d pointer events but no device in "
                       "the table claims it (pointer namespace) -- it was unplugged "
                       "mid-run, or the table cannot establish its identity." % (did, n))
        for did, n in sorted(devids_joy.items()):
            if ("joystick", str(did)) not in claimed:
                r.note("devid %d produced %d joystick axis events but no device "
                       "in the joystick namespace claims it -- it was unplugged "
                       "mid-run, or the table cannot establish its identity." % (did, n))

        # The keyboard side, asked correctly.
        try:
            kbds_live = int(head.get("rawkbds", -1))
        except ValueError:
            kbds_live = -1
        if devids_btn:
            r.info["mouse_button_devids"] = ", ".join(
                "%d(%d)" % (d, n) for d, n in sorted(devids_btn.items()))
        if devids_key:
            r.info["key_devids"] = ", ".join(
                "%d(%d)" % (d, n) for d, n in sorted(devids_key.items()))
            if kbds_live > 0:
                # Enumeration does not establish registration or a raw-key identity.
                # Legacy input still uses constant devid 0, not a device identity.
                for did, n in sorted(devids_key.items()):
                    if did != 0 and ("keyboard", str(did)) not in claimed:
                        r.note("devid %d produced %d key events but no device "
                               "in the table claims it (keyboard namespace). rawkbds %d counts "
                               "enumerated/bound keyboards and does not prove "
                               "successful registration; this header alone "
                               "cannot establish raw-key identity." % (did, n, kbds_live))
            else:
                # The legacy path. devid 0 is a constant, not an identity.
                # Patch 468: an 'x' carries no key, so a hidden tap on the pad
                # (or a hidden click on a second raw mouse) lands here with its
                # pointer's devid; a devid the closing table gives to a pointer
                # device is not a keyboard claiming an identity.  The same
                # exclusion covers a '+'/'-' whose key is not in MOUSE_KEYS on a
                # pointer's devid: the raw path dispatches extra buttons as
                # K_MOUSE1 + j for j >= 6, which keys.h names K_MWHEELUP and
                # K_JOY1..3, so a 7-button mouse writes exactly that shape.
                pointer_ids = set(int(did) for dtype, did, name in devmaps
                                  if dtype in POINTER_TYPES and _digits(did))
                joy_ids = set(int(did) for dtype, did, name in devmaps
                              if dtype == "joy" and _digits(did))
                if set(devids_key) - {0} - pointer_ids - joy_ids:
                    r.note("key events carry devid(s) other than 0 with no "
                           "closing-table identity. Legacy keyboard input uses "
                           "a hardcoded 0, but non-keyboard devices can supply "
                           "keys or disappear mid-run; raw-key identity is unavailable.")
                else:
                    r.info["key_attribution"] = (
                        "not available -- raw keyboard is not bound, so legacy "
                        "keyboard events carry a hardcoded devid 0 that names no "
                        "device (and is NOT the mouse that may hold devid 0). "
                        "Pointer/controller key IDs do not establish raw-key identity.")

        # The two tables disagreeing means the device set changed mid-run.
        before = set((d[0], d[2]) for d in devs)
        after = set((d[0], d[2]) for d in devmaps)
        for dtype, name in sorted(after - before):
            r.note("%s %r appeared DURING the run -- it is in the closing table "
                   "and not the opening one." % (dtype, name))
        for dtype, name in sorted(before - after):
            r.note("%s %r VANISHED during the run -- it was enumerated at the "
                   "start and is gone from the closing table." % (dtype, name))

        # Patch 301's bound-device count and Patch 303's table are written from
        # the same rawmice[] array, so they agree unless the device set changed
        # between raw-input init and the journal opening.  Worth saying when it
        # does; not worth accusing anyone over.
        if "rawmice" in head:
            try:
                mice_hdr = int(head["rawmice"])
            except ValueError:
                mice_hdr = -1
            mice_tbl = len([d for d in real if d[0] == "mouse"])
            if mice_hdr >= 0 and mice_hdr != mice_tbl:
                r.note("header says rawmice %d but the device table lists %d "
                       "physical mice -- the device set changed between raw "
                       "input initialising and this journal opening."
                       % (mice_hdr, mice_tbl))

        resolved = len([d for d in devmaps if d[1] not in ("-", "unset")])
        if not resolved and not wl_seat:
            r.info["devices_resolved"] = ("none -- no ENUMERATED device was ever "
                                          "allocated a devid. Note this says "
                                          "nothing about whether the file has "
                                          "events: injected ones carry a devid "
                                          "no device owns.")

    # Patch 2289: devices that arrived or left mid-journal.  Facts about the
    # run, never a verdict: a re-plugged dongle, a USB KVM switch and a
    # Bluetooth reconnect all do this.  A returning device carries its old
    # devid; 'unset' is one that had not reported yet.  The only fault is a
    # time the writer cannot produce: one past the closing trailer.
    if devchanges:
        arrived = sum(1 for d in devchanges if d[1] == "+")
        r.info["device_changes"] = "%d arrived, %d left" % (arrived, len(devchanges) - arrived)
        for ln, sign, when, dtype, did, count, name in devchanges:
            if end_seen and not bad_clock and not bad_boundary_clock and when > clock + TIME_EPS:
                r.fault("line %d: 'dev%s' says t=%.6f but the journal closes at %.6f"
                        % (ln, sign, when, clock))
        for ln, sign, when, dtype, did, count, name in devchanges[:12]:
            r.note("line %d: %s %r (devid %s) %s at t=%.3f s; %d present after it"
                   % (ln, dtype, name, did, "arrived" if sign == "+" else "left",
                      when, count))
        if len(devchanges) > 12:
            r.note("%d more device arrivals/removals are not listed" % (len(devchanges) - 12))
        if (head.get("rawmice") == "0" and not nonwin
                and any(d[1] == "+" and d[3] == "mouse" for d in devchanges)):
            first = next(d for d in devchanges if d[1] == "+" and d[3] == "mouse")
            r.note("a mouse arrived at t=%.3f s (line %d): from then on its motion is raw "
                   "input, not the cursor path the header's rawmice 0 describes" % (first[2], first[0]))
    if devlost and not bad_devlost:
        r.info["device_changes_dropped"] = devlost
        r.note("%d device arrival(s)/removal(s) were dropped by the engine before they could be "
               "written (more than its hand-off ring holds inside one frame), so the 'dev+'/'dev-' "
               "records are incomplete; the 'dev'/'devmap' tables still give the device set at each end "
               "(Patch 2289)." % devlost)
    if padoff and not bad_padoff:
        r.info["touchpad_refused"] = padoff
        r.note("%d handle-less mouse report(s) were refused because a precision touchpad had "
               "reported contact within the last half second: the whole report while the "
               "touchpad is off (in_rawinput_touchpad 0), or only its motion while a mouse "
               "that had moved was present (the pad's taps and clicks still count). A laptop "
               "with a mouse plugged in does this; counted apart from injected input, and the "
               "refused part did not reach the game (Patch 2289)." % padoff)
    # Patch 2289: input the game took that no enumerated device reported. Facts
    # for review, never a verdict: remote play, Steam Input, remappers, software
    # KVMs and on-screen keyboards all send input this way.
    if saw_src and not bad_src and any(srctot):
        r.info["other_sources"] = ", ".join("%s %d" % (n, v) for n, v in zip(SRC_KINDS, srctot) if v)
        froms = [n for b, n in SRC_FROM if srcfrom & b]
        r.info["other_sources_from"] = ", ".join(froms) if froms else "not given"
        r.note("input that no enumerated device reported reached the game: %s (from: %s). "
               "Remote play, Steam Input, remappers, software KVMs, touch screens and "
               "on-screen keyboards send input this way (Patch 2289) -- review, never "
               "auto-reject." % (r.info["other_sources"], r.info["other_sources_from"]))

    # THE IDENTITY IS CHECKED BEFORE THE FRAME-MARKER BAIL-OUT, deliberately.
    # It reads 'v' records, which are written per accumulate-frame by the client;
    # 'f' markers are written per non-empty EVENT DRAIN. Those are independent,
    # and a file can legitimately have the first without the second -- a journal
    # in which the view turned but no input event arrived, which is exactly what
    # a +left/+right arm produces. Returning early here meant the whole Patch 305
    # falsifier reported nothing at all: the check that had to be tested was the
    # one being skipped, and its silence read as "nothing to say".
    # The input table's leftisright is the identity's starting sign; 'c' records
    # follow it from there. Absent ("-" or a pre-312 file) is the unflipped default.
    idhead = head
    lir = next((v for (n, v, d) in inputcvars if n == "leftisright"), None)
    if lir not in (None, "-") and "leftisright" not in head:
        idhead = dict(head, leftisright=lir)
    controller = bool(devids_joy) or any(
        t == "joy" and did not in ("-", "unset") for t, did, _n in devs + devmaps)
    angle_bases, angle_unbound = {}, set()
    cmdjoin = None
    if (angle_authority or {}).get("commands") is not None:
        try:
            cmdjoin = command_join(r, cframes, views, angle_trace, angle_authority["commands"],
                                   angle_authority.get("tick"))
        except Exception as exc:    # P2391 review H5: no join, never a lost identity result
            cmdjoin = None
            r.info["cmdjoin_skipped"] = "join error (%s)" % type(exc).__name__
    if angle_trace is not None:
        if cap_seen or not end_seen:
            angle_trace.bad = True  # partial captures do not publish full source totals
        scope = angle_authority or {}
        angle_trace.cmdjoin = cmdjoin
        angle_bases, angle_unbound = angle_trace.resolve(
            r, views, scope.get("operations", {}), scope.get("nonce"))
        angle_trace.account_predicted(r, angle_bases, angle_unbound)
    if noncanon:
        r.info.setdefault("identity_blind", "%d count(s) not in the engine's %%g form" % noncanon)
    snaps = {}
    if kt_pending is not None and not cap_seen:
        r.fault("line %d: a 'kt' record with no 'v' after it (the engine writes one just before its view)"
                % kt_pending[0])
    check_identity(r, idhead, views, controller=controller,
                   unavailable="v" in bad_observers,
                   angle_bases=angle_bases, angle_unbound=angle_unbound, snaps=snaps)
    kturn_chk.finish(r, kb_bad, turn_changed, threaded)
    if angle_trace is not None:
        angle_trace.count_predicted(r, views, snaps)
    # Patch 312, and ABOVE the same bail-out for the same reason -- plus its own:
    # the join is the one check whose most interesting subject is a file with
    # counts that reached no view at all.
    if bad_pointer or bad_observers:
        r.note("counts join unavailable: unusable pointer/observer data in this "
               "journal; partial or non-finite terms are not measurements.")
    else:
        check_counts_join(r, joins, bool(inputcvars))
        check_declared_transforms(r, dwins, bool(inputcvars))

    # Patch 416: the run nonce, noted into the journal by the client when the
    # server issues one.  REPORTED AND NOT CHECKED, and the distinction is the
    # whole of what this tool may say about it: `in_journal_note` is an ungated
    # console command, so a note is a claim by whoever was at the keyboard.  The
    # only thing that makes it evidence is agreeing with the `.rec` this journal
    # pairs with, and that join is the caller's to make (tools/rcptcheck.py does
    # it for a receipt).
    nonces = []
    for n in notes_seen:
        f = n.split()
        if len(f) == 2 and f[0] == "nonce":
            nonces.append(f[1])
    if nonces:
        r.info["nonce"] = nonces[-1] if len(nonces) == 1 else \
            "%s (%d notes)" % (nonces[-1], len(nonces))
        if len(set(nonces)) > 1:
            # TWO DIFFERENT NUMBERS IS NOT A FAULT and there is a legitimate
            # path to it: a Multi-Session resume issues a new nonce into a
            # journal that is still open.  It is also what the Patch 416 defect
            # looked like -- a run inheriting the previous run's number -- so it
            # is worth a note either way, and the .rec says which it is.
            r.note("this journal names %d different nonces (%s) -- a resume "
                   "does that legitimately; so did a client holding a stale one "
                   "before Patch 416. The .rec is what tells them apart."
                   % (len(set(nonces)), ", ".join(sorted(set(nonces)))))

    # 'f' is written iff a drain was non-empty and events are journalled only
    # inside that drain (in_generic.c IN_Commands), so no 'f' and no events is a
    # journal of nothing happening; events with no 'f' are missing records.
    if not frames:
        if events:
            r.fault("%d input event(s) and no 'f' record -- events are journalled "
                    "only inside a non-empty drain, which writes its 'f' first, "
                    "so frame records are missing" % events)
        else:
            r.note("no frame markers and no input events: nothing was drained "
                   "while the journal was open -- a journal of nothing "
                   "happening, not a missing record")
            # Any angle in such a file came from somewhere other than a
            # device (a console +left drives one), so the identity can hold on
            # every frame and still have measured no input: never OK.
            r.info["identity_blind"] = "no frame markers and no input events"

    span = (last_f - first_f) if (first_f is not None and last_f is not None) else 0
    if first_f is not None:
        r.info["first_frame_at"] = first_f
    if span > 0:
        r.info["frame_rate"] = frames / span
        if events:
            r.info["events_per_sec"] = events / span
            r.info["events_per_frame"] = events / float(frames)

    for name in sorted(bad_backend_counts):
        r.info.pop(name, None)
        r.note("%s count unavailable: unusable or contradictory backend observations "
               "cannot establish a whole total or measured zero; independent "
               "finite prefix observations are separate." % name)

    if bad_loss:
        r.info.pop("dropped", None)
        r.note("drop count unavailable: an unusable loss declaration cannot "
               "establish a complete total or a measured zero; independent "
               "finite angle/count observations are separate.")

    if bad_close_time:
        r.info.pop("time", None)
        r.note("closing duration unavailable: it contradicts the recorded "
               "prefix clock; independently finite prefix rates and "
               "angle/count observations are separate.")

    if bad_boundary_clock:
        for key in ("time", "truncated_at"):
            r.info.pop(key, None)
        r.note("boundary timing unavailable: unsupported closing record shape; "
               "independently finite prefix rates are separate.")

    if bad_clock:
        for key in ("time", "truncated_at", "first_frame_at", "frame_rate", "events_per_sec"):
            r.info.pop(key, None)
        r.note("timing measurements unavailable: an unusable journal clock is "
               "not a healthy duration or rate; finite input comparisons are separate.")

    if seqs:
        r.info["movesequence"] = "%d..%d" % (min(seqs), max(seqs))
        back = sum(1 for a, b in zip(seqs, seqs[1:]) if b < a)
        if back:
            r.fault("movesequence goes backwards %d times -- a journal spans one "
                    "run and cl.movesequence only resets on a map change, which "
                    "drops the journal" % back)

    # ---- the synth poison (engine Patch 202, sourced by Patch 311) ---------
    if synthflag:
        r.info["synth"] = "1"
        src = [n.split("SYNTH source", 1)[1].strip()
               for n in notes_seen if "SYNTH source" in n]
        if src:
            r.info["synth_source"] = ", ".join(sorted(set(src)))
            r.note("synth 1 (source: %s) -- this journal contains INJECTED "
                   "events and is NOT admissible as a record of anything a "
                   "person did. `plugin` means a native DLL called the engine's "
                   "own input API; `in_journal_synth` means the format test "
                   "command. They are the same flag and very different facts."
                   % r.info["synth_source"])
        else:
            # Pre-311: the flag exists but nothing recorded who set it. Do NOT
            # say "in_journal_synth" here, which is what this tool used to do --
            # on a pre-311 file the source is genuinely unknown, and naming the
            # innocent one would be an attribution the file does not support.
            r.note("synth 1 -- this journal contains INJECTED events and is NOT "
                   "admissible. The SOURCE is not recorded: this file predates "
                   "engine Patch 311, so it cannot say whether the test command "
                   "or a plugin put them there.")

    for n in notes_seen:
        r.note("mark: %s" % n)
    if notes_seen:
        r.info["marks"] = len(notes_seen)


    if events == 0:
        r.note("no input events at all. That is the EXPECTED result for a "
               "scripted config: a console +forward is a command-buffer entry "
               "and never passes through in_newevent, so it cannot appear here.")

    return r


# ---------------------------------------------------------------------------
# THE COUNTS JOIN -- engine Patch 312 (plan item P294b)
# ---------------------------------------------------------------------------
# WHAT IT IS FOR, and why the yaw identity below is not enough on its own.
#
# Patch 293 proves the angle is a fixed multiple of the counts. But BOTH of its
# sides are computed by the engine from the same mx, so it tests the engine's
# multiplication and not the player: a hook that rewrites the accumulated delta
# UPSTREAM of mx gets a conforming 293 record for free, and the yaw it produces
# is the doctored one. That is the FTE shape of what momentum.dll already does to
# CInput::ApplyMouse, and 293's own essay says so.
#
# This joins the other end. The 'm' records are transcribed straight off the
# event ring during the drain; the counts on the 'd'/'v' pair are read out of
# mouse->delta[] in IN_MoveMouse. Those are the two ends of exactly the window
# such a hook occupies, so a disagreement between them IS that hook.
#
#     sum(m.dx over the window)  ==  raw
#       where raw is the 'd' record if the frame had one, and the 'v' record's
#       own dx if it did not -- a missing 'd' being the engine's positive claim
#       that the pipeline passed the counts through untouched.
#
# MEASURED BEFORE THE PATCH WAS WRITTEN, on every journal in the tree: 45,447 'v'
# records including one real 4976-tick PB, and the join holds on 45,384 of 45,384
# covered frames, 100.000000%. So it needed no new key to join on.
#
# Simulated against that same PB, a delta-mutating hook touching 93.68% of frames
# moves 293's median residual from 0.121000 to 0.121001 degrees -- the sixth
# decimal -- and moves this check from 0.00% to 93.68%. Detection is integer-exact
# per frame against a measured false-positive floor of zero, so one frame is
# enough. The two checks are complementary rather than redundant: a hook that
# faithfully re-emits the counts and mutates only the angle passes this and fails
# 293 instead.
#
# WHAT IT DOES NOT COVER, because overselling it would be worse than not having
# it: an edit to the event ring BEFORE the drain is recorded as truth by the 'm'
# record itself, and so is an overwrite of the _GRID GetRawInputData pointer.
# Anyone who can hook the journal's own writer authors the whole file. This check
# spans the ring read to the delta read, and claims nothing outside it.
#
# EXEMPTIONS, both of which the file discloses itself rather than the reader
# assuming them:
#   - the FIRST window of a file, which began before `begin` and is short by an
#     unknowable amount. The engine deliberately does NOT fix this by clearing
#     the pending delta at in_journal_begin: that would throw away counts the
#     player already made, and the engine must not alter a player's aim to tidy
#     its own evidence.
#   - a window holding an 'a' record. An absolute position can put counts into
#     the view that were journalled as 'a' and never as 'm', so the two sides are
#     not measuring the same thing there. Reported, never faulted.
def check_counts_join(r, joins, post312):
    if not joins:
        return
    # The comparison is between integer device counts and wants to be exact. The
    # tolerance exists only because the engine writes the raw pair with %g, i.e.
    # six significant digits, so a large sum could round in the file.
    # P2170: from what %g can have rounded, not a fixed 1e-3 (a header gain scaled
    # up a millionfold turned a 1e-4-count view delta with no report behind it into
    # degrees: 30 Nov review C). Whole reports under 1e6 print exactly, and so then
    # does their sum: equal or broken. A fractional report (Wayland's 1/256 steps)
    # and the delta it feeds lose up to 5e-6 of themselves each; only those
    # magnitudes widen the bound (cancelling pairs of whole reports widen nothing),
    # and past FRACTION_MAX of them in one frame the journal is never clean.
    # Clean only within what the net sum can carry: a cancelling fractional pair adds magnitude, not net (review B
    # R3 Q2). Broken only past what %g can have rounded off each printed report and the delta (the engine prints
    # them with %g, which the reader holds them to): honest reports of both signs in one frame keep their rounding
    # however much they cancel (review A R4-1, 1/256-step reversals). Between the two: never clean, not a fault.
    def off(a, b, mags, halves):
        if not mags and abs(a) < 1e6:
            return 2 if abs(a - b) > 1e-9 else 0
        if abs(a - b) <= max(1e-9, 5e-6 * (min(mags, 4 * abs(a) + 8) + abs(b))):
            return 0
        return 1 if abs(a - b) <= halves + print_half(b) + 1e-9 else 2
    checked = broke = unjoinable = withd = abs_fed = rounded = 0
    transformed_checked = transformed_unjoinable = 0
    worst = []
    for (ln, mx, my, rx, ry, flags, nm, na, had_d, ax, ay, hx, hy) in joins[1:]:
        if max(ax, ay) > FRACTION_MAX:
            r.info.setdefault("identity_blind", "fractional reports past %g counts in one frame" % FRACTION_MAX)
        if had_d:
            withd += 1
        if na:
            unjoinable += 1
            # P2170: only an absolute record that fed the view (its window does not join exactly) blocks a clean word;
            # a pointer-enter or warp at the journal's start feeds nothing (14 of 22 fleet journals with one)
            abs_fed += bool(off(mx, rx, ax, hx) or off(my, ry, ay, hy))
            if had_d:
                transformed_unjoinable += 1
            continue
        checked += 1
        if had_d:
            transformed_checked += 1
        state = max(off(mx, rx, ax, hx), off(my, ry, ay, hy))
        rounded += state == 1
        if state == 2:
            broke += 1
            if len(worst) < 8:
                worst.append((ln, mx, my, rx, ry, nm))
    r.info["join_checked"] = checked
    r.info["join_broke"] = broke
    r.info["join_rounded"] = rounded
    r.info["join_transforms"] = withd
    # Opportunities are windows closed by emitted v records, not render frames.
    # The transform counts overlay the checked/unjoinable partition, and exclude
    # the same first window that the existing join exempts.
    r.info["join_windows"] = len(joins)
    r.info["join_first_exempt"] = 1
    r.info["join_unjoinable"] = unjoinable
    r.info["join_transforms_checked"] = transformed_checked
    r.info["join_transforms_unjoinable"] = transformed_unjoinable
    r.info["join_declared_transform_profile"] = bool(post312)
    # P2170: a declared transform ('d') or absolute pointer input ('a') takes that frame's view delta out of the join,
    # so the journal never reads clean (fleet, 6 Dec: 32 and 23 of 545 journals, of which 2 and 4 read OK).
    if withd:
        r.info.setdefault("identity_blind", "the input pipeline declared a transform ('d') on %d frame(s)" % withd)
    if abs_fed:
        r.info.setdefault("identity_blind", "absolute pointer input ('a') fed the view on %d frame(s)" % abs_fed)
    if rounded:
        r.info.setdefault("identity_blind", "%d frame(s) join only within the print's rounding of reports that "
                          "cancel" % rounded)

    if withd:
        r.note("%d of %d view frames carry a 'd' record: the input pipeline "
               "changed the counts on the way through (in_xflip, a discard "
               "while the cursor was free, the touch-path boost, or a menu or "
               "CSQC consumer). Disclosed, not suspicious -- the engine states "
               "what it did and the join is made against the stated value."
               % (withd, len(joins) - 1))
    if unjoinable:
        r.note("%d view frames could not be joined because an absolute-position "
               "record fell in the same window: those counts entered the view "
               "as 'a' and never as 'm', so the two sides are not measuring the "
               "same quantity. Not a finding." % unjoinable)
    if not checked:
        r.note("no joinable view frames -- the counts join had nothing to test.")
        return

    if not broke:
        r.note("counts join HOLDS on all %d joinable view frames: every view "
               "delta equals the raw reports the ring delivered for it."
               % checked)
        return

    pct = 100.0 * broke / checked
    detail = "; ".join("line %d: sum(m)=(%g,%g) but raw=(%g,%g) over %d report(s)"
                       % (ln, mx, my, rx, ry, nm) for (ln, mx, my, rx, ry, nm) in worst)
    if not post312:
        # P2170: never clean either: a header without Patch 312's `input` lines would otherwise let a view delta with
        # no raw report behind it stand (30 Nov review C, its old-header arms). Fleet, 6 Dec: 0 such journals.
        r.info.setdefault("identity_blind", "counts join unanswerable: no Patch 312 input header")
        # ABSENT IS NOT ZERO. Without the 'd' record this file cannot say whether
        # a difference was a legitimate transform or a mutated delta, and naming
        # it a fault would accuse every pre-312 recording that merely had
        # in_xflip set or a console opened mid-run.
        r.note("counts join differs on %d of %d view frames (%.2f%%), but this "
               "journal PREDATES engine Patch 312 and carries no 'd' records, so "
               "a legitimate pipeline transform cannot be told from a mutated "
               "delta. Unanswerable rather than failed. %s"
               % (broke, checked, pct, detail))
        return
    # A post-312 file states its own transforms, so a residual difference is two
    # statements of one quantity disagreeing -- the definition this tool reserves
    # a fault for.
    r.fault("COUNTS JOIN BROKEN on %d of %d view frames (%.2f%%): the view delta "
            "does not equal the raw reports the ring delivered, and the journal "
            "declared no transform for them. This is the signature of something "
            "rewriting the accumulated mouse delta between the event ring and "
            "IN_MoveMouse. %s" % (broke, checked, pct, detail))


# P2390: a 'd' record says the pipeline changed the counts. What it can do to one pointer's counts in one frame
# (IN_MoveMouse): in_xflip negates x, the free cursor / a menu / CSQC / the weapon wheel / a TAS lock drop both,
# a touch-type pointer outside strafing scales both by TOUCH_GAIN, and touch strafing (a strafe flag on the 'v')
# replaces them. Fleet, 16 Dec, 1,159 evidence journals, 77 with 'd': 83,851 frames dropped both, 22 were the
# touch gain (Wayland absolute pointer), none anything else. Any other view delta beside a 'd' is the counts join
# broken (review B R5 S1); the frame stays out of a clean word either way. Judged only with exactly one pointer in
# the window: two mix their transforms, and none means counts drained before the open.
def check_declared_transforms(r, dwins, post312):
    if not dwins or not post312:
        return

    def near(a, b):
        return abs(a - b) <= 5e-6 * (abs(a) + abs(b)) + 1e-9

    bad, judged = [], 0
    for (ln, (rx, ry), (vx, vy), flags, devs, xflip, xmoved) in dwins:
        if flags & (VF_STRAFE_X | VF_STRAFE_Y) or len(devs) != 1 or xmoved:
            continue
        judged += 1
        if vx == 0 and vy == 0:
            continue
        try:
            ex = -rx if q_atof(xflip) else rx
        except (ValueError, TypeError):
            continue
        if (near(vx, ex) and near(vy, ry)) or (near(vx, TOUCH_GAIN * ex) and near(vy, TOUCH_GAIN * ry)):
            continue
        bad.append((ln, rx, ry, vx, vy))
    r.info["join_transforms_judged"] = judged
    if bad:
        ln, rx, ry, vx, vy = bad[0]
        r.fault("DECLARED TRANSFORM DOES NOT EXPLAIN THE VIEW on %d of %d frame(s) with a 'd' record: the engine "
                "can negate x (in_xflip), drop the counts or scale a touch pointer's by %g, and none of those turns "
                "the declared raw counts into the view delta. First at line %d: raw (%g,%g), view (%g,%g)."
                % (len(bad), judged, TOUCH_GAIN, ln, rx, ry, vx, vy))


# P2390: the keyboard term (kpitch, kyaw) is the client's own number; Patch 305 records the realised change so the
# identity closes on a keyboard turn, and until now nothing checked it (review B N4). With `kturn 1` the 'kt' record
# carries what CL_AdjustAngles read, so the term is recomputed exactly (cl_input.c):
#   yaw   = q*(left - right), q = (cl_yawspeed2 if the second pair is in use, else cl_yawspeed) x speed x ft,
#           negated under leftisright; nothing while +strafe is held; plus the `rotate` share;
#           cl_yawspeed_ground instead of cl_yawspeed where the keys carry KT_GROUND (P2803: standing; the first pair
#           only, and only above 0: anything else with that bit is unusable settings);
#   pitch = p*(lookdown - lookup + back - forward), p = cl_pitchspeed x speed x ft, +forward/+back only with +klook;
#   speed = cl_anglespeedkey while +speed is held, else 1; ruleset_allow_frj 0 clamps it to 2 and the rates to
#   900/700 (the server's FPD flags can clamp them too, so both readings are taken);
#   each key's fraction is CL_KeyState's: held 1, pressed this frame 0.5, released and re-pressed 0.75, pressed and
#   released 0.25, else 0.
# A term that differs is a FAULT, and so are held bits that contradict the 'kb' records or a press or release with
# no 'kb' change behind it (BLIND under cl_threadedphysics, where an old build's KeyDown could race the input thread).
# Never clean, not a fault: a `rotate` share; a frame of KT_FT_MAX or more; a frame that ends after its 'v', ends
# more than KT_LEAD before the 'v' before it, begins more than KT_LEAD before the 'v' before last, or overlaps the
# last frame; a frame with a key held throughout that does not tile onto the last (the key turned the frame before
# too) unless the window changed a bit the turn reads; a 'v' with no 'kt' while the 'kb' records hold a key that turns
# on its own; a turn press its frame did not see; an effective rate past KT_YAW_MAX/KT_PITCH_MAX; more than
# KT_SETTINGS_MAX turn settings in one window; a turn speed changed mid-journal; a 'kt' not next to its 'v'; and a
# turn-button change typed, from an alias, or not backed by its own key event in the window (a release may be backed
# by a key the console took, 'x', or a focus-loss release-all; the first window is exempt, its keys were drained
# before the journal opened). What it shows is that the client-written keys, settings and
# times agree with each other, not that a person pressed the keys: the journal's clock is the client's, and tying
# it to the server's is the REC join's.
def _key_fraction(state):
    held, down, up = state & 1, state & 2, state & 4
    if down and up:
        return 0.75 if held else 0.25
    if down:
        return 0.5 if held else 0.0
    return 1.0 if held and not up else 0.0


def _kturn_expect(keys, rot, ft, s, lir):
    """-> (yaw readings, pitch readings, yaw rate, pitch rate) or None for unusable settings."""
    try:
        ys, ys2, ps = (q_atof(s[n]) for n in ("cl_yawspeed", "cl_yawspeed2", "cl_pitchspeed"))
        ask, frj = q_atof(s["cl_anglespeedkey"]), q_atoi(s["ruleset_allow_frj"])
        flip = q_atoi(lir) != 0
    except (KeyError, ValueError, TypeError):
        return None
    frac = [_key_fraction(keys >> (3 * slot) & 7) for slot in range(8)]
    if keys & KT_GROUND:
        try:
            ys = q_atof(s["cl_yawspeed_ground"])
        except (KeyError, ValueError, TypeError):
            return None
        if not ys > 0 or keys & KT_STRAFE or frac[KT_SLOT_LEFT2] or frac[KT_SLOT_RIGHT2]:
            return None
    speed = (min(max(ask, -2.0), 2.0) if not frj else ask) if keys & KT_SPEED else 1.0
    if keys & KT_STRAFE:
        left = right = 0.0
        yrate = 0.0
    else:
        second = frac[KT_SLOT_LEFT2] or frac[KT_SLOT_RIGHT2]
        left, right = (frac[KT_SLOT_LEFT2], frac[KT_SLOT_RIGHT2]) if second else (frac[KT_SLOT_LEFT], frac[KT_SLOT_RIGHT])
        yrate = (ys2 if second else ys) * speed
    prate = ps * speed
    pitchf = frac[KT_SLOT_LOOKDOWN] - frac[KT_SLOT_LOOKUP]
    if keys & KT_KLOOK:
        pitchf += frac[KT_SLOT_BACK] - frac[KT_SLOT_FORWARD]
    yaws, pitches = set(), set()
    for clamp in ((False, True) if frj else (True,)):
        q = (min(max(yrate, -900.0), 900.0) if clamp else yrate) * ft
        q = -q if flip else q
        yaws.add(q * left - q * right + rot)
        pitches.add((min(max(prate, -700.0), 700.0) if clamp else prate) * ft * pitchf)
    if not all(math.isfinite(x) for x in yaws | pitches):
        return None
    return yaws, pitches, abs(yrate * (left - right)), abs(prate * pitchf)


def _kturn_held_through(keys):
    """A slot the frame read that was held the whole frame (state 1)."""
    slots = [KT_SLOT_LOOKUP, KT_SLOT_LOOKDOWN]
    if not keys & KT_STRAFE:
        slots += [KT_SLOT_LEFT, KT_SLOT_RIGHT, KT_SLOT_LEFT2, KT_SLOT_RIGHT2]
    if keys & KT_KLOOK:
        slots += [KT_SLOT_FORWARD, KT_SLOT_BACK]
    return any(keys >> (3 * s) & 7 == 1 for s in slots)


def _kturn_shape(held_at, changes):
    """The 'kb' bits whose change in a window can leave a held key's frame not tiling onto the last: what the turn
    reads (+forward/+back only while +klook is held at either end of the window)."""
    klook = bool((held_at or 0) & KB_KLOOK) or any(bit == 8 for bit, _n, _k in changes)
    return (1 << 6) - 1 | KB_KLOOK | KB_STRAFE | ((1 << KT_SLOT_FORWARD | 1 << KT_SLOT_BACK) if klook else 0)


def _kturn_heldbits(keys):
    """The held bits a 'kt' reads, as the 'kb' mask: (mask of bits read, bits held)."""
    read = held = 0
    slots = [KT_SLOT_LOOKUP, KT_SLOT_LOOKDOWN]
    if not keys & KT_STRAFE:
        slots += [KT_SLOT_LEFT, KT_SLOT_RIGHT, KT_SLOT_LEFT2, KT_SLOT_RIGHT2]
    if keys & KT_KLOOK:
        slots += [KT_SLOT_FORWARD, KT_SLOT_BACK]
    for slot in slots:
        read |= 1 << slot
        held |= (keys >> (3 * slot) & 1) << slot
    read |= KB_SPEED | KB_STRAFE | KB_KLOOK
    held |= (KB_SPEED if keys & KT_SPEED else 0) | (KB_STRAFE if keys & KT_STRAFE else 0) | \
        (KB_KLOOK if keys & KT_KLOOK else 0)
    return read, held


class KTurnCheck:
    """Judges each keyboard frame as its 'v' arrives (O(1) state; see the block above)."""

    def __init__(self, kturn):
        self.kturn = kturn
        self.used = 0
        self.prev_end = None
        self.last_end = None    # the last 'kt' end written: the engine's '-' steps from it (in_jrn_kendlast)
        self.missing, self.wrong, self.keybad, self.loose = [], [], [], {}

    def _blind(self, why):
        self.loose[why] = self.loose.get(why, 0) + 1

    def frame(self, v, kt, settings, changes, vclock, lir, apart, vprev=()):
        kp, ky = v[6] or 0.0, v[7] or 0.0
        self.used += bool(kp or ky)
        if not self.kturn:
            return
        if kt is None:
            if apart:
                self._blind("'kt' not next to its 'v'")
            elif kp or ky:
                self.missing.append(v[0])
            return
        _ln, end, ft, keys, rot, n, held_at = kt
        last, self.last_end = self.last_end, end
        if ft is None:          # '-': the step from the last 'kt' end
            if last is None or end < last:
                self.missing.append(v[0])
                return
            ft = end - last
        timing = None
        if n != 1:
            timing = "several frames in one view"
        elif ft >= KT_FT_MAX:
            timing = "frame time"
        elif end > vclock + KT_ANCHOR:
            timing = "frame ends after its view"
        elif end < (vprev[-1] if vprev else 0.0) - KT_LEAD:
            timing = "frame ends before the view before it"
        elif vprev and end - ft < (vprev[0] if len(vprev) == 2 else 0.0) - KT_LEAD:
            timing = "frame begins before the view before last"   # (the open, for the second view)
        elif self.prev_end is not None and end - ft < self.prev_end - KT_CHAIN:
            timing = "frames overlap"
        elif _kturn_held_through(keys) and not _kturn_shape(held_at, changes) & sum({1 << b for b, _n, _k in changes}) \
                and (self.prev_end is None or abs(end - ft - self.prev_end) > KT_CHAIN):
            timing = "a held key's frame does not follow the last"   # it turned in the frame before, too
        self.prev_end = end if self.prev_end is None else max(self.prev_end, end)
        if held_at is None:
            self.keybad.append((v[0], "no 'kb' before it"))
        else:
            read, held = _kturn_heldbits(keys)
            if held_at & read != held:
                self.keybad.append((v[0], "held keys %#x, the 'kb' records say %#x" % (held, held_at & read)))
            # a turn key pressed in this window shows in its frame (a release can land in a quiet frame, and so
            # can a press whose turn the other key cancelled: never clean, not a fault)
            if any(now and key != -2 and bit < 6 and read >> bit & 1 and not keys >> (3 * bit) & 2
                   for bit, now, key in changes):
                self._blind("a press its frame did not see")
            for slot in range(8):
                state = keys >> (3 * slot) & 7
                for edge, now in ((2, 1), (4, 0)):
                    if state & edge and not any(bit == slot and was == now for bit, was, _k in changes):
                        self.keybad.append((v[0], "a %s with no 'kb' change" % ("press" if now else "release")))
        if timing:
            self._blind(timing)
            return
        if rot:
            self._blind("rotate")
            return
        if len(settings) > KT_SETTINGS_MAX:
            self._blind("turn speeds")
            return
        found = None
        for s in settings:
            e = _kturn_expect(keys, 0.0, ft, s, s.get("leftisright", lir))
            if e is None:
                continue
            if e[2] > KT_YAW_MAX or e[3] > KT_PITCH_MAX:
                found = "ceiling"
                continue
            if any(abs(ky - y) <= KT_TOL_ABS + KT_TOL_REL * abs(y) for y in e[0]) and \
                    any(abs(kp - p) <= KT_TOL_ABS + KT_TOL_REL * abs(p) for p in e[1]):
                return
            found = found or "differs"
        if found == "ceiling":
            self._blind("turn speed past %g/%g deg/s" % (KT_YAW_MAX, KT_PITCH_MAX))
        elif found is None:
            self._blind("turn speeds")
        else:
            self.wrong.append((v[0], kp, ky, keys, ft))

    def still(self, v, held, settings):
        """A view with no keyboard term while the 'kb' records hold a turn key that turns on its own: CL_AdjustAngles
        would have turned it, so this frame's turn was left out (merged into another)."""
        if not self.kturn or not held & ((1 << 6) - 1 | KB_KLOOK):
            return
        keys = sum(1 << (3 * slot) for slot in range(8) if held >> slot & 1)
        keys |= (KT_SPEED if held & KB_SPEED else 0) | (KT_STRAFE if held & KB_STRAFE else 0) | \
            (KT_KLOOK if held & KB_KLOOK else 0)
        for s in settings:
            e = _kturn_expect(keys, 0.0, 1.0, s, s.get("leftisright", "0"))
            if e is None or not (all(y for y in e[0]) or all(p for p in e[1])):
                return
        self._blind("a held turn key turned nothing")

    def finish(self, r, kb_bad=(), turn_changed=False, threaded=False):
        if not self.used and not self.missing and not self.wrong and not self.keybad and not self.loose:
            return
        r.info["kturn_frames"] = self.used
        if not self.kturn:
            if self.used:
                r.info["kturn_unchecked"] = self.used
                if KTURN_OLD_BLIND:
                    r.info.setdefault("identity_blind", "a keyboard turn on %d frame(s) that this journal cannot "
                                      "check (no Patch 2390 'kt' records)" % self.used)
            return
        loose = sum(self.loose.values())
        # client-reported keys, speeds and times agree with the term; not evidence of a person
        r.info["kturn_matched"] = max(0, self.used - len(self.missing) - len(self.wrong) - loose)
        if turn_changed:
            r.info.setdefault("identity_blind", "a turn speed changed during the journal")
        kb_lines = sorted(set(ln for ln, why in kb_bad))
        if kb_lines:
            r.info["kturn_unbacked_buttons"] = len(kb_lines)
            r.info.setdefault("identity_blind", "%d turn-button change(s) typed, from an alias or with no key event "
                              "behind them (first at line %d)" % (len(kb_lines), kb_lines[0]))
        if loose:
            r.info["kturn_unchecked"] = loose
            r.info.setdefault("identity_blind", "a keyboard turn on %d frame(s) that cannot be checked (%s)" % (
                loose, ", ".join("%s %d" % kv for kv in sorted(self.loose.items()))))
        if self.missing:
            r.fault("%d frame(s) carry a keyboard turn with no 'kt' record (first at line %d), but the header says "
                    "kturn 1: the engine writes one before every such view, so this file was edited or assembled"
                    % (len(self.missing), self.missing[0]))
        if self.keybad and threaded:    # KeyDown can race the input thread under cl_threadedphysics
            r.info.setdefault("identity_blind", "turn keys and their records disagree on %d frame(s) under "
                              "cl_threadedphysics" % len(set(ln for ln, _w in self.keybad)))
        elif self.keybad:
            r.fault("TURN KEYS CONTRADICT THEIR RECORDS on %d frame(s): first at line %d, %s"
                    % (len(set(ln for ln, _w in self.keybad)), self.keybad[0][0], self.keybad[0][1]))
        if self.wrong:
            ln, kp, ky, keys, ft = self.wrong[0]
            r.fault("KEYBOARD TURN THE KEYS DID NOT MAKE on %d frame(s): the turn buttons and turn speeds recorded "
                    "give another value. First: line %d, kyaw %.6f, kpitch %.6f (keys %#x, frame %.6f s)."
                    % (len(self.wrong), ln, ky, kp, keys, ft))


# ---------------------------------------------------------------------------
# THE YAW IDENTITY -- engine Patch 293
# ---------------------------------------------------------------------------
# With m_filter 0 and m_accel 0 the engine's mouse path is one exact line:
#
#     viewanglechange[YAW] -= m_yaw * (sensitivity * in_sensitivityscale) * dx
#
# so for an unmodified client every frame's yaw change is a FIXED multiple of the
# integer device counts that frame drained.  Anything that sits between the
# device and the angle and changes the number -- which is where this class of
# cheat lives, because it is the only place the value is both final and still a
# mouse delta -- breaks the equality on every frame it touches.
#
# WHAT THIS IS AND IS NOT.  It is an algebraic identity, not a statistic: a
# violation is arithmetic, not a probability.  It says nothing whatever about
# whether a HUMAN produced the counts -- a replayed or synthesised stream
# satisfies it perfectly.  It answers only "did the angle come from the counts".
#
# WHY THE CHECK IS SKIPPED RATHER THAN FAILED in several cases below: a check
# that reports a fault it cannot distinguish from a configuration is worse than
# no check, because the first false accusation is what people remember.
def _angle_uint(word, bits=64, positive=False):
    if not word or len(word) > 20 or any(c < "0" or c > "9" for c in word):
        raise ValueError("noncanonical angle-operation integer")
    value = int(word)
    if str(value) != word or value >= (1 << bits) or (positive and not value):
        raise ValueError("angle-operation integer outside canonical range")
    return value


def _angle_hex(word, size):
    if len(word) != size * 2 or any(c not in "0123456789abcdef" for c in word):
        raise ValueError("noncanonical angle-operation hex")
    return bytes.fromhex(word)


def _angle_pose(words):
    if len(words) != 3:
        raise ValueError("angle-operation pose needs three float32 words")
    pose = tuple(struct.unpack(">f", _angle_hex(w, 4))[0] for w in words)
    if not all(math.isfinite(v) for v in pose):
        raise ValueError("nonfinite angle-operation pose")
    return pose


def angle_wire(wirefmt, wirehex):
    """The finite v1 QW ABS subset; preserve actual encoded bytes, not endpoints."""
    widths = {"qwabs1n": 1, "qwabs2n": 2, "qwabs4n": 4}
    if wirefmt not in widths:
        raise ValueError("unsupported angle-operation wire format")
    width = widths[wirefmt]
    wire = _angle_hex(wirehex, 1 + 3 * width)
    if wire[0] != 10:  # svc_setangle, with no reason/seat/basis payload
        raise ValueError("angle-operation wire is not ordinary QW ABS")
    if width == 4:
        pose = struct.unpack("<fff", wire[1:])
    else:
        values = struct.unpack("<" + ("bbb" if width == 1 else "hhh"), wire[1:])
        pose = tuple(v * (360.0 / (1 << (8 * width))) for v in values)
    if not all(math.isfinite(v) for v in pose):
        raise ValueError("nonfinite angle-operation wire")
    return tuple(pose)


def angle_delta(wirefmt, wirehex):
    """P1865: svcfte_setangledelta (85) with three angle16, the form FTE clients get for most server
    angle sets (PEXT2_SETANGLEDELTA). The client adds each float32 delta to its float32 view."""
    if wirefmt != "qwdel2n":
        raise ValueError("unsupported angle-operation wire format")
    wire = _angle_hex(wirehex, 7)
    if wire[0] != 85:
        raise ValueError("angle-operation wire is not a QW setangledelta")
    return tuple(_f32(v * (360.0 / 65536)) for v in struct.unpack("<hhh", wire[1:]))


def angle_operation(wirefmt, wirehex):
    """('abs', pose) or ('delta', delta); anything else is unsupported."""
    if wirefmt == "qwdel2n":
        return "delta", angle_delta(wirefmt, wirehex)
    return "abs", angle_wire(wirefmt, wirehex)


def _f32(value):
    return struct.unpack("<f", struct.pack("<f", value))[0]


ANGLE_DELTA_RANGE = 1000000.0   # AC_DeltaInRange: outside it the engine sends the old way and writes no row


def delta_wire(target, lastcmd):
    """The bytes SV_SendFixAngle sends (AC_DeltaWire): float32 newa = target - SHORT2ANGLE(lastcmd), then
    MSG_WriteAngle16's float32 rounding, little-endian. None outside AC_DeltaInRange (no license, never a fault)."""
    if not all(math.isfinite(t) and abs(t) <= ANGLE_DELTA_RANGE for t in target):
        return None
    out = [85]
    for t, l in zip(target, lastcmd):
        newa = _f32(t - l * (360.0 / 65536))
        scaled = _f32(newa * _f32(65536.0 / 360.0))
        v = int(_f32(scaled + 0.5)) if newa >= 0 else int(_f32(scaled - 0.5))
        v &= 65535
        out += [v & 255, v >> 8]
    return bytes(out).hex()


def _short_span(angles, short):
    """P136 sends a lerp of two neighbouring frames' views (cl_input.c:2161-2165) and ANGLE2SHORT truncates, so a
    command's short lies within one unit of the truncated span of the views it could have been resampled from;
    the journal prints views to 1e-6 deg. Taken modulo 65536 (yaw wraps)."""
    if not angles or not all(math.isfinite(a) and abs(a) <= V_YAW_MAX for a in angles):
        return False                # P1869 review 1: a huge finite angle overflowed int() below
    ds = [((int(a * 65536 / 360.0) - short + 32768) & 0xffff) - 32768 for a in angles]
    return min(ds) - 1 <= 0 <= max(ds) + 1


def angle_ack_row(words):
    """P1865 REC row: angleack <pk> <mt> <row> <nonce> <opid> <cmdseq> <angles s16x3 hex>."""
    if len(words) != 8 or words[0] != "angleack":
        raise ValueError("angleack needs pk mt row nonce opid cmdseq angles")
    tuple(_angle_uint(w, 32) for w in words[1:4])     # AC_U32, as the native readers take pk/mt/row
    _angle_hex(words[4], 16)
    return {"nonce": words[4], "opid": _angle_uint(words[5], positive=True),
            "cmdseq": _angle_uint(words[6], 32), "angles": struct.unpack(">hhh", _angle_hex(words[7], 6))}


def angle_server_row(words):
    """Shared strict REC schema; authority comes from server artifact custody. P1865: a qwdel2n row adds the
    server's target (float32 bits), the lastcmd angles it subtracted (shorts) and the outgoing packet sequence."""
    delta = len(words) > 7 and words[7] == "qwdel2n"
    if len(words) != (13 if delta else 9) or words[0] != "angleop":
        raise ValueError("angleop needs pk mt row nonce opid basis wirefmt wirehex"
                         + (" target lastcmd lastseq seq" if delta else ""))
    context = tuple(_angle_uint(w, 32) for w in words[1:4])   # AC_U32 (P1865 codec #5: was 31 bits here only)
    _angle_hex(words[4], 16)
    opid = _angle_uint(words[5], positive=True)
    basis = _angle_uint(words[6], 32)
    angle_operation(words[7], words[8])
    row = {"context": context, "nonce": words[4], "opid": opid,
           "basis": basis, "wirefmt": words[7], "wirehex": words[8]}
    if delta:
        row["target"] = _angle_pose([words[9][i:i + 8] for i in (0, 8, 16)]) if len(words[9]) == 24 else \
            _angle_pose(["x"])
        raw = _angle_hex(words[10], 6)
        row["lastcmd"] = struct.unpack(">hhh", raw)
        row["lastseq"] = _angle_uint(words[11], 32)
        row["seq"] = _angle_uint(words[12], 32)
        # A wire that is not target minus lastcmd, or a target outside the engine's range, licenses nothing; the
        # native verifier accepts the row's shape, so neither is a schema fault here.
        row["consistent"] = delta_wire(row["target"], row["lastcmd"]) == words[8]
    return row


# P1869: 271 stored journals, 8.5M 'v' rows (28 Nov): |yaw| <= 360 (CL_ClampPitch normalises it), |pitch| <= 89.
# 720 keeps the |yaw| x 2^-22 tolerance under 2e-4 deg a frame (review 2: 3600 allowed ~0.8 deg/s of free drift).
# A pitch past 90 may be honest (a local server's maxpitch; the journal does not record it): that frame's pitch is
# not judged, counted as clamp, and nothing else changes (review 3: marking the stream unusable erased other faults).
V_YAW_MAX = 720.0
V_PITCH_MAX = 90.0
GAIN_MAX = 3.0          # P2170: deg per count; m_yaw 0.022 x sensitivity 100 is 2.2
def print_half(v):
    """P2170: the most %g (six significant digits) can have rounded off the value it printed as v: half a unit in v's
    sixth digit. Rounding never lowers the leading digit's place, so v's place bounds the true value's."""
    return 0.0 if not v else 5.0 * 10.0 ** (int(("%.5e" % v).split("e")[1]) - 6)


FRACTION_MAX = 2000.0   # P2170: counts of fractional (rounded) reports in one frame


def _rem360(x):
    """math.remainder(x, 360) that cannot raise: a non-finite angle is NaN, which compares false everywhere and so
    binds nothing (P1869: inf in a journal 'v' line raised here and the journal's content check never ran)."""
    return math.remainder(x, 360.0) if math.isfinite(x) else math.nan


class AngleCauseTrace:
    """Sparse opt-in observations. Unbound context abstains; it is not a license.

    Baseline capture precedes input but serialization follows its v. End0 never
    refers to a v. This is arithmetic/custody correspondence, NOT attestation of
    hardware or of the client. No endpoint/time-nearness lookup exists here.
    """
    kinds = {"angleop", "anglebaseline", "angleend"}

    def __init__(self):
        self.operations = []
        self.baselines = {}
        self.ends = {}
        self.keys = set()
        self.lastop = {}
        self.lastend = 0
        self.bad = False
        self.frames = []          # P1865: (line, cl.movesequence, abs) of every `f` record (P2391: _check_hid's list)
        self.predicted_candidates = []
        self.late = 0             # P2170: operations numbered below one already seen for their nonce
        self.cmdjoin = None       # P2391: command_join's {cmd: status}, set before resolve
        self.authority = {}
        self.snap_candidates = []   # P2391: (frame line, previous view, baseline pose) of op-less moved baselines

    def capture(self, words, line, views):
        if len(words) < 2 or words[1] != "0":
            raise ValueError("angle annotation requires canonical serialization dt0")
        kind = words[0]
        if kind == "angleop":
            delta = len(words) > 5 and words[5] == "qwdel2n"
            if len(words) != (16 if delta else 15):
                raise ValueError("angleop needs source, disposition, two poses and interval"
                                 + (" and packet" if delta else ""))
            _angle_hex(words[2], 16)
            opid = _angle_uint(words[3], positive=True)
            basis = _angle_uint(words[4], 32)
            angle_operation(words[5], words[6])
            if words[7] not in {"direct", "predicted", "consumed", "interleaved"}:
                raise ValueError("unknown angle-operation disposition")
            pre, post = _angle_pose(words[8:11]), _angle_pose(words[11:14])
            serial = _angle_uint(words[14], positive=True)
            if serial <= self.lastend:
                raise ValueError("angle operation refers to a closed interval")
            key = (words[2], opid)
            if key in self.keys:
                raise ValueError("duplicate angle-operation identity")
            # P2170: a reliable set resent after a newer one is parsed late (rigs at 750 ms / 12% loss: 5 of 109 and
            # 2 of 107 operations), and faulted the journal. It binds nothing: an absolute set has no packet or ack
            # to place it, so a late one could be spent at any frame (review B F2). Its frame stays unresolved.
            late = opid < self.lastop.get(words[2], 0)
            self.late += late
            self.keys.add(key)
            self.lastop[words[2]] = max(opid, self.lastop.get(words[2], 0))
            self.operations.append({"nonce": words[2], "opid": opid, "basis": basis, "late": late,
                                    "wirefmt": words[5], "wirehex": words[6],
                                    "disposition": words[7], "pre": pre, "post": post,
                                    "interval": serial, "line": line, "views": views,
                                    "packet": _angle_uint(words[15], 32) if delta else None})
            return
        serial = _angle_uint(words[2], positive=True) if len(words) >= 3 else 0
        if kind == "anglebaseline":
            if len(words) != 6 or serial <= self.lastend or serial in self.baselines:
                raise ValueError("duplicate/malformed anglebaseline")
            self.baselines[serial] = (_angle_pose(words[3:6]), line, views)
        elif kind == "angleend":
            if len(words) != 7 or serial <= self.lastend:
                raise ValueError("duplicate/reversed/malformed angleend")
            pose = _angle_pose(words[3:6])
            ordinal = _angle_uint(words[6])
            if ordinal and ordinal != views:
                raise ValueError("angleend is not the latest actual v ordinal")
            self.ends[serial] = (pose, ordinal, line, views)
            self.lastend = serial

    # P1865 round 3: THE ENGINE'S REAL ORDER. CL_Frame parses packets first (an angle operation lands there), then
    # IN_Commands writes `f <cl.movesequence>` only on a frame that drained input (in_generic.c:1764-1779), then
    # CL_SendCmd accumulates the view, writes `v` if it moved, and on a send CLQW_SendCmd numbers the command from the
    # netchan (cl_input.c:3040) and cl.movesequence is incremented straight after (cl_input.c:3750). So a label is
    # the command the frame is BUILDING: frames labelled k build command k, sent before the first `f` labelled > k.
    # (Measured on a real turning client: the server's lastcmd 881 is the view of the last frame labelled 881, and
    # ack command 882 lies between the views of the frames labelled 882.) Its angle is P136's resample `cmdlag`
    # behind the send, a lerp of two neighbouring frames (cl_input.c:2161-2165), so it is held to the span of views
    # it could have come from, never to one view. P396 turns the sample history with an operation, so views before
    # one inside the window count rotated as well.
    #
    # THESE CHECKS LICENSE NOTHING. The labels are the client's own and a client can write any it likes, so a delta
    # is never accounted on them: a frame whose operations are all server-matched but include a delta is HELD
    # (unresolved, as before P1865) and counted, and "framed" says only that the labels it carries agree. Accounting
    # waits for a full ordered join of every REC command to the frame that built it (see the P1865 design note).
    DELTA_SPAN = 3      # a command window wider than this many commands (sparse `f`) is unknown, never agreement

    def _labels(self):
        if getattr(self, "_label_index", None) is None:
            lines = [f[0] for f in self.frames]
            seqs = [f[1] for f in self.frames]
            self._label_index = (lines, seqs, all(a <= b for a, b in zip(seqs, seqs[1:])))
        return self._label_index

    def _command_window(self, seq):
        """(the first `f` line labelled > seq -- command seq went out before it -- or None, and the (line, label) of
        the last `f` labelled < seq before it, a frame of an earlier command whose view P136 may lerp from, or None)."""
        lines, seqs, monotone = self._labels()
        if not monotone:
            return None, None
        i = bisect.bisect_right(seqs, seq)
        hi = lines[i] if i < len(lines) else None
        j = bisect.bisect_left(seqs, seq, 0, i) - 1
        return hi, ((lines[j], seqs[j]) if j >= 0 else None)

    def _span(self, views, vlines, lo, hi, rotate=None):
        a, b = bisect.bisect_left(vlines, lo), bisect.bisect_left(vlines, hi)
        out = []
        for v in views[max(a - 1, 0):b]:      # the view in effect at lo, then every view before hi
            out.append((v[4], v[5]))
            if rotate is not None and v[0] < rotate[0]:
                out.append((v[4] + rotate[1][0], v[5] + rotate[1][1]))
        return out

    def _quiet(self, op, lo, hi):
        return not any(lo < o["line"] < hi for o in self.operations if o is not op)

    JOIN_WIDTH = 64     # P2391: commands one accounting may need joined; wider is unknown, never agreement
    # P2391: the client picks lastcmd anywhere in command lastseq's window (P136 resample slack), so a delta's size is
    # free within that window's span. Fleet 16 Dec: 6 of 7 joined honest deltas <= 2 deg (5 <= 0.5); review B min0 8.5.
    STEER_MAX = 2.0

    def steer_range(self, op, server, views, vlines):
        """P2391: degrees the views of command lastseq's window span (the resample slack a delta's size rides on)."""
        hi, lo = self._command_window(server["lastseq"])
        hi = op["line"] if hi is None or hi > op["line"] else hi
        if lo is None or lo[0] >= hi:
            return None
        span = self._span(views, vlines, lo[0], hi)
        return max(max(_rem360(a[i] - span[0][i]) for a in span) - min(_rem360(a[i] - span[0][i]) for a in span)
                   for i in (0, 1))

    def moved_baselines(self, views):
        """P2391: sorted (baseline line, pose) of op-less intervals whose pose left the previous view before their
        input (a forced turn the journal records no operation for: a predicted teleport's snap, a reset, a load)."""
        withops = {o["interval"] for o in self.operations}
        out = []
        for serial, end in self.ends.items():
            base, ordinal = self.baselines.get(serial), end[1]
            if base is None or serial in withops or not 2 <= ordinal <= len(views):
                continue
            prev = views[ordinal - 2]
            if base[0][2] != 0 or any(abs(_rem360(a - b)) > 0.000000500001
                                      for a, b in ((base[0][0], prev[4]), (base[0][1], prev[5]))):
                out.append((base[1], base[0]))
        out.sort(key=lambda m: m[0])
        return out

    def joined(self, lo, hi):
        """P2391: every command lo..hi ran on the server and joined its own frames (command_join)."""
        st = self.cmdjoin
        return bool(st) and 0 <= hi - lo <= self.JOIN_WIDTH and all(st.get(c) == "joined" for c in range(lo, hi + 1))

    def delta_framed(self, op, server, views, vlines, current):
        """True when the client's labels agree with the server's lastcmd (steering) and ack (banking), False when
        they contradict them, None when they cannot bound the commands. Never a license (see above)."""
        ack = server.get("ack")
        s, line = server["lastseq"], op["line"]
        # Steering: command lastseq was sent before the operation arrived.
        hi, lo = self._command_window(s)
        hi = line if hi is None or hi > line else hi
        if lo is None or lo[0] >= hi or lo[1] < s - self.DELTA_SPAN or not self._quiet(op, lo[0], hi):
            steering = None
        else:
            span = self._span(views, vlines, lo[0], hi)
            steering = all(_short_span([a[i] for a in span], server["lastcmd"][i]) for i in (0, 1))
        if steering is False:
            return False
        if ack is None:
            return None
        c = ack["cmdseq"]
        hi, lo = self._command_window(c)
        if c <= s or (hi is not None and (line > hi or current[0] > hi)):
            return False     # applied after the command that acknowledged its packet was built
        if hi is None or lo is None or lo[1] < c - self.DELTA_SPAN or not self._quiet(op, lo[0], hi):
            return None
        rot = tuple(_rem360(b - a) for a, b in zip(op["pre"][:2], op["post"][:2]))
        span = self._span(views, vlines, lo[0], hi, rotate=(line, rot))
        banking = all(_short_span([a[i] for a in span], ack["angles"][i]) for i in (0, 1))
        return banking and steering

    def resolve(self, r, views, authority, nonce):
        bases, unbound, accounted = {}, set(), 0
        self.authority = authority
        self._views = views
        joined_deltas, steer_max = 0, 0.0
        faults_before = len(r.faults)
        r.info["anglecause_operations"] = len(self.operations)
        r.info["anglecause_intervals"] = len(self.ends)
        assigned = set()
        nondirect = set()
        held = framed = 0
        vlines = [v[0] for v in views]
        self.predicted_candidates = []
        self.snap_candidates = []
        by_interval = {}
        for op in self.operations:
            by_interval.setdefault(op["interval"], []).append(op)
            if (not self.bad and op["interval"] not in self.ends
                    and op["views"] < len(views)):
                r.fault("angle operation crosses a recorded input without its closure")

        # %.6f in the existing v loses at most half a decimal microdegree.
        # Intermediates use the exact native float32 observations instead.
        def close(a, b, printed=False):
            eps = 0.000000500001 if printed else 0.0
            return all(abs(_rem360(x - y)) <= eps
                       for x, y in zip(a, b))

        # P2170: these poses become the identity's baselines, held to the views' range: a yaw tolerance grows with
        # |yaw|, and a pitch past V_PITCH_MAX switches that frame's pitch judgement off. Roll is always 0.
        def ranged(*poses):
            return all(abs(p) <= V_PITCH_MAX and abs(y) <= V_YAW_MAX and r_ == 0 for p, y, r_ in poses)

        for serial, end in self.ends.items():
            base = self.baselines.get(serial)
            if base is None or base[1] >= end[2] or base[2] != end[3]:
                r.fault("angle interval has no unique adjacent-view baseline")
                continue
            ep, ordinal, endline, _ = end
            if not ordinal:
                continue  # no v: absolutely no previous/next-frame permission
            if ordinal > len(views) or ordinal in assigned:
                r.fault("angle interval reuses a v ordinal")
                continue
            assigned.add(ordinal)
            current = views[ordinal - 1]
            if not (current[0] < base[1] < endline):
                r.fault("angle baseline/end serialization does not follow its v")
                continue
            if ordinal == 1:
                continue  # the existing identity's unjudged seed
            previous = views[ordinal - 2]
            cursor = (previous[4], previous[5], 0.0)
            valid = ranged(ep, base[0]) and close(ep, (current[4], current[5], 0.0), printed=True)
            count = 0
            deltas, all_bound, predicted = [], True, []
            direct = True
            for op in by_interval.get(serial, []):
                kind, value = angle_operation(op["wirefmt"], op["wirehex"])
                # P1865: a delta lands where the client's own float32 add puts it, from its observed pre.
                target = value if kind == "abs" else tuple(_f32(d + p) for d, p in zip(value, op["pre"]))
                server = authority.get((op["nonce"], op["opid"]))
                bound = (server is not None and op["nonce"] == nonce and not op["late"]
                         and all(server[k] == op[k] for k in
                                 ("nonce", "opid", "basis", "wirefmt", "wirehex")))
                if bound and kind == "delta":
                    # custody: the server's own row, consistent, for the packet the client parsed it from
                    bound = op["packet"] == server.get("seq") and bool(server.get("consistent"))
                    if bound:
                        deltas.append((op, server))
                if not bound:
                    all_bound = False
                elif op["disposition"] == "predicted":
                    predicted.append((op, kind, value))
                elif op["disposition"] != "direct":
                    nondirect.add(current[0])
                direct = direct and op["disposition"] == "direct"
                # P2391: a predicted operation lands where the client's own snap left it: within one angle16 step
                # (review: honest corrections were 0 in 247 of 270; PRED_CORRECTION's 0.05 was a free turn)
                landed = (op["post"] == target if op["disposition"] == "direct" else
                          op["disposition"] == "predicted" and
                          all(abs(_rem360(op["post"][i] - op["pre"][i])) <= self.PRED_EXACT for i in (0, 1)))
                valid = (valid and previous[0] < op["line"] < current[0] and ranged(op["pre"], op["post"])
                         and op["views"] == ordinal - 1 and bound and landed
                         and close(op["pre"], cursor, printed=(count == 0))
                         and op["pre"][2] == 0 and op["post"][2] == 0)
                cursor = op["post"]
                count += 1
            if not count and valid and base[0][2] == 0 and not close(base[0], cursor, printed=True):
                self.snap_candidates.append((current[0], previous, base[0]))   # moved before its input: a snap?
            valid = valid and base[0][2] == 0 and close(base[0], cursor, printed=not count)
            if valid and direct and not deltas:
                bases[current[0]] = (base[0][0], base[0][1], previous[0])
                accounted += count
                continue
            if valid and direct:
                held += 1   # every operation server-matched, but a delta: client labels alone license nothing
                if all(self.delta_framed(op, server, views, vlines, current) for op, server in deltas):
                    framed += 1
                    # P2391: labels the command join pinned around each delta, from its steering to its ack
                    try:
                        spans = [self.steer_range(op, server, views, vlines) for op, server in deltas]
                        steer = max(spans) if None not in spans else 360.0
                        ok = steer <= self.STEER_MAX and all(
                            server.get("ack") and self.joined(server["lastseq"] - CMDJOIN_SPAN,
                                                              server["ack"]["cmdseq"] + 1) for _op, server in deltas)
                    except Exception:   # P2391 review H5: an accounting error accounts nothing, never ends the read
                        ok = False
                    if ok:
                        bases[current[0]] = (base[0][0], base[0][1], previous[0])
                        accounted += count
                        joined_deltas += 1
                        steer_max = max(steer_max, steer)
                        continue
                unbound.add(current[0])
                continue
            unbound.add(current[0])
            if all_bound and predicted:
                self.predicted_candidates.append(
                    (current[0], predicted, (base[0][0], base[0][1], previous[0]) if valid and len(predicted) == count
                     else None))
        if set(self.baselines) != set(self.ends):
            r.fault("unpaired angle baseline/end annotation")
        r.info["anglecause_accounted_operations"] = accounted
        r.info["anglecause_accounted_frames"] = len(bases)
        r.info["anglecause_unbound_frames"] = len(unbound)
        # P1865: server-matched frames held back because they carry a delta, and those whose labels agree
        r.info["anglecause_delta_held_frames"] = held
        r.info["anglecause_delta_framed_frames"] = framed
        r.info["anglecause_delta_joined_frames"] = joined_deltas      # P2391: accounted (in accounted_frames)
        r.info["anglecause_delta_steer_max"] = round(steer_max, 3)
        r.info["anglecause_late_operations"] = self.late
        r.info["anglecause_predicted_frames"] = 0   # settled by count_predicted once the identity has run
        r.info["anglecause_unapplied_frames"] = len(unbound & nondirect)   # consumed by CSQC or interleaved
        complete = not self.bad and len(r.faults) == faults_before
        r.info["anglecause_observations_complete"] = complete
        if not complete:
            bases = {}
            unbound = {v[0] for v in views[1:]}
            self.predicted_candidates = []
            for key in ("anglecause_operations", "anglecause_intervals",
                        "anglecause_accounted_operations", "anglecause_accounted_frames",
                        "anglecause_unbound_frames", "anglecause_delta_held_frames",
                        "anglecause_delta_framed_frames", "anglecause_delta_joined_frames",
                        "anglecause_delta_steer_max",
                        "anglecause_predicted_frames",
                        "anglecause_unapplied_frames", "anglecause_late_operations"):
                r.info[key] = None
        return bases, unbound

    # P1865 round 3: "predicted" is the client's own word (CSQC_PredictAngleCorrect changed the delta), so a frame is
    # counted as predicted only when the operation then moved the view by almost nothing AND an earlier frame, after
    # the previous operation, snapped by about what the operation carried: for a delta its wired value, for ABS the
    # way to its target from the view before the snap. Each snap backs one operation.
    PRED_CORRECTION = 0.05      # deg the client may still apply after its own snap
    PRED_WINDOW = 4096          # views searched back, never past the previous operation

    def count_predicted(self, r, views, snaps):
        if r.info.get("anglecause_observations_complete") is not True:
            return
        vlines = [v[0] for v in views]
        used, count = set(), 0

        def near(res, exp):
            return all(res[i] is not None and abs(_rem360(res[i] - exp[i])) <= max(0.5, 0.05 * abs(exp[i]))
                       for i in (0, 1))

        for _frame, ops, _acct in self.predicted_candidates:
            ok = True
            for op, kind, value in ops:
                if not all(abs(_rem360(op["post"][i] - op["pre"][i])) <= self.PRED_CORRECTION
                           for i in (0, 1)):
                    ok = False
                    break
                prior = max((o["line"] for o in self.operations if o["line"] < op["line"]), default=0)
                k = bisect.bisect_left(vlines, op["line"])
                found = None
                for idx in range(k - 1, max(k - self.PRED_WINDOW, 1) - 1, -1):
                    v = views[idx]
                    if v[0] <= prior:
                        break
                    res = snaps.get(v[0])
                    if res is None or v[0] in used:
                        continue
                    p = views[idx - 1]
                    exp = value[:2] if kind == "delta" else (_rem360(value[0] - p[4]),
                                                             _rem360(value[1] - p[5]))
                    if near(res, exp):
                        found = v[0]
                        break
                if found is None:
                    ok = False
                    break
                used.add(found)
            count += ok
        r.info["anglecause_predicted_frames"] = count

    # P2391: a predicted operation's snap is ACCOUNTED, not just counted. The snap is an op-less interval whose
    # baseline moved before its input (P401's predicted teleport); it counts when, on each axis, the move is exactly
    # the server's wired rotation or lands exactly on the server's own target, to one angle16 step; when the snap's
    # frame builds a command lastseq-2..lastseq+1 (fleet 16 Dec: 91 of 91 accounted, 72 at +1); when snap_licensed
    # holds; and when every command from the snap's own (less CMDJOIN_SPAN) to the one after the operation's ack
    # joined its frames, so those labels are the server's commands. Relative (qwdel2n) sets only: absolute ones carry
    # no lastseq. The operation's frame (moved at most PRED_EXACT) is accounted with it.
    PRED_EXACT = 360.0 / 65536 + 0.000001
    PRED_LABELS = (-2, 1)

    def snap_licensed(self, off, pose, prev, server, op, vlines):
        """P2391 review F1: the rotation branch let a snap at or before lastseq widen lastseq's window (the client
        sends lastcmd = P - F, the server wires target - lastcmd, the snap lands at target + F: 25-84 deg free). So a
        snap at or before lastseq must land on the server's target on both axes; one after it (+1) needs lastseq's
        window and the view the snap left (P) both within STEER_MAX of lastcmd, the direct path's bound."""
        target = server.get("target")
        if off <= 0:
            return target is not None and all(abs(_rem360(pose[i] - target[i])) <= self.PRED_EXACT for i in (0, 1))
        lastcmd = [x * 360.0 / 65536 for x in server["lastcmd"][:2]]
        steer = self.steer_range(op, server, self._views, vlines)
        return steer is not None and steer <= self.STEER_MAX and all(
            abs(_rem360(prev[4 + i] - lastcmd[i])) <= self.STEER_MAX for i in (0, 1))

    def account_predicted(self, r, bases, unbound):
        if r.info.get("anglecause_observations_complete") is not True or not self.cmdjoin:
            return
        lines, seqs, monotone = self._labels()
        if not monotone:
            return
        vlines = [v[0] for v in self._views]
        snaps = sorted(self.snap_candidates, key=lambda s: s[0])
        slines = [s[0] for s in snaps]
        olines = sorted(o["line"] for o in self.operations)
        used, done = set(), 0
        for frame, ops, acct in self.predicted_candidates:
            try:    # P2391 review H5: an accounting error accounts nothing, never ends the read
                if acct is None or len(ops) != 1:
                    continue
                op, kind, value = ops[0]
                server = self.authority.get((op["nonce"], op["opid"])) or {}
                if kind != "delta" or not server.get("ack") or server.get("lastseq") is None:
                    continue
                target = server.get("target")
                k = bisect.bisect_left(olines, op["line"])
                prior = olines[k - 1] if k else 0
                found = None
                for idx in range(bisect.bisect_left(slines, op["line"]) - 1, -1, -1):   # review 2: from the op back
                    s = snaps[idx]
                    if s[0] <= prior:
                        break
                    if s[0] in used:
                        continue
                    prev, pose = s[1], s[2]
                    rot = (_rem360(pose[0] - prev[4]), _rem360(pose[1] - prev[5]))
                    if all(abs(_rem360(rot[i] - value[i])) <= self.PRED_EXACT or
                           (target is not None and abs(_rem360(pose[i] - target[i])) <= self.PRED_EXACT)
                           for i in (0, 1)):
                        found = s
                        break
                if found is None:
                    continue
                i = bisect.bisect_left(lines, found[0]) - 1
                off = seqs[i] - server["lastseq"] if i >= 0 else None
                if off is None or not self.PRED_LABELS[0] <= off <= self.PRED_LABELS[1] or \
                        not self.snap_licensed(off, found[2], found[1], server, op, vlines) or \
                        not self.joined(seqs[i] - CMDJOIN_SPAN, server["ack"]["cmdseq"] + 1):
                    continue
            except Exception:
                continue
            used.add(found[0])
            bases[found[0]] = (found[2][0], found[2][1], found[1][0])
            unbound.discard(found[0])
            bases[frame] = acct
            unbound.discard(frame)
            done += 1
        r.info["anglecause_predicted_accounted"] = done
        if done:    # review: resolve's totals predate these
            r.info["anglecause_accounted_operations"] += done
            r.info["anglecause_accounted_frames"] = len(bases)
            r.info["anglecause_unbound_frames"] = len(unbound)


# P2391: THE COMMAND JOIN. Every command the server ran (REC `cseq` numbers, input_angles and mover ticks: server
# custody) is held to the journal frames labelled with it, in order (AngleCauseTrace's engine-order note: frames
# labelled k build command k, sent before the first `f` labelled > k). Its sent short must lie in the P136 span of
# its window, and its mover tick (the msec the server accepted, summed) at the journal clock of its send, within
# CMDJOIN_LATE of its neighbours' offset. A relabel that moves a window leaves commands frameless, contradicted or
# off the clock (P2169 review B F1). AngleCauseTrace's accounting reads the statuses (joined()).
CMDJOIN_SPAN = 3        # a window reaching back further than this many commands for its first view is unbounded
CMDJOIN_LATE = 0.050    # s a send may stray from its neighbours' clock offset
CMDJOIN_NEIGH = 32      # commands either side whose offsets give the local one
CMDJOIN_MAX_COMMANDS = 400000   # fleet 16 Dec: honest max 81,183 a journal
CMDJOIN_MAX_OPS = 5000          # fleet 16 Dec: honest max 91
CMDJOIN_WINDOW_WORK = 4096      # span entries one window may build, views x (1 + its operations); honest max 498
                                # (501 files). Review 2 B1: 10k views x 1k ops in one window took 1.5 GB


def _set_at_send(moved, mlines, flines, i, shorts):
    """Review 2 H1: CSQC_Input_Frame can set input_angles and the view at the send (WarpOp_InputFrame on !r and save
    loads, cl_warpop.qc:1325-1330; also resume count-in, saveloc hold, ghosting), after that frame's v. The journal
    shows it as the next op-less moved baseline, after the window's closing `f` and before the next one; the sent
    short equals its pose to one unit (ANGLE2SHORT truncates)."""
    k = bisect.bisect_right(mlines, flines[i])
    if k >= len(moved) or (i + 1 < len(flines) and moved[k][0] > flines[i + 1]):
        return False
    pose = moved[k][1]
    return all(abs(((int(pose[q] * 65536 / 360.0) - shorts[q] + 32768) & 0xffff) - 32768) <= 1 for q in (0, 1))


def command_join(r, frames, views, trace, commands, tick):
    """frames: (line, label, abs) of every `f`; commands: (cmd, mover tick, pitch, yaw) of each REC move in order,
    first row of each command, every session. -> {cmd: status} (joined, contradicted, unknown, unbounded, late,
    open), or None when the journal cannot be joined (r.info cmdjoin_skipped says why); r.info cmdjoin_* counts."""
    if not frames or not commands:
        r.info["cmdjoin_skipped"] = "no frames" if not frames else "no commands"
        return None
    seqs = [f[1] for f in frames]
    if any(b < a for a, b in zip(seqs, seqs[1:])):
        r.info["cmdjoin_skipped"] = "labels step back"      # the movesequence fault above
        return None
    # A resume or retry restarts the client's numbers (a backward step: a new session) and the journal is one
    # connection's. Join the one session whose numbers overlap the journal's labels; when several do, the last, and
    # only if its numbers span the labels (review 2: never a session the journal cannot be told apart from).
    sessions, cur = [], []
    for cmd in commands:
        if cur and cmd[0] < cur[-1][0]:
            sessions.append(cur)
            cur = []
        cur.append(cmd)
    sessions.append(cur)
    near = [s for s in sessions if s[0][0] <= seqs[-1] and s[-1][0] >= seqs[0]]
    if len(near) > 1 and not (near[-1][0][0] <= seqs[0] + CMDJOIN_NEIGH and near[-1][-1][0] >= seqs[-1] - CMDJOIN_NEIGH):
        r.info["cmdjoin_skipped"] = "%d sessions overlap the journal's labels" % len(near)
        return None
    commands = near[-1] if near else sessions[-1]
    ops = [] if trace is None else sorted((o["line"], o["pre"], o["post"]) for o in trace.operations)
    if len(commands) > CMDJOIN_MAX_COMMANDS or len(ops) > CMDJOIN_MAX_OPS:
        r.info["cmdjoin_skipped"] = "%d commands, %d operations: over the join's budget" % (len(commands), len(ops))
        return None
    oplines = [o[0] for o in ops]
    # P2391 review: CL_AngleHistoryFollow rotates the P136 history at a forced turn the journal shows only as an
    # op-less moved baseline (cl_input.c:2125-2139); a window holding one, or a journal with no angle trace to show
    # one, cannot contradict: unknown.
    moved = None if trace is None else trace.moved_baselines(views)
    mlines = None if moved is None else [m[0] for m in moved]
    vlines = [v[0] for v in views]
    flines = [f[0] for f in frames]
    status, offs, devs = {}, {}, {}
    order = []
    for c, mt, pitch, yaw in commands:
        if not seqs[0] <= c <= seqs[-1] or c in status:
            continue
        i = bisect.bisect_right(seqs, c)
        j = bisect.bisect_left(seqs, c, 0, i) - 1
        if i >= len(frames) or j < 0:
            status[c] = "open"          # the journal's first or last command: one side of its window is not here
            continue
        if seqs[j] < c - CMDJOIN_SPAN:
            status[c] = "unbounded"
            continue
        lo, hi = flines[j], flines[i]
        a, b = bisect.bisect_left(vlines, lo), bisect.bisect_left(vlines, hi)
        here = views[max(a - 1, 0):b]
        o0, o1 = bisect.bisect_right(oplines, lo), bisect.bisect_left(oplines, hi)
        if len(here) * (1 + o1 - o0) > CMDJOIN_WINDOW_WORK:
            status[c] = "unknown"
            continue
        span = [(v[4], v[5]) for v in here]
        for ol, pre, post in ops[o0:o1]:
            rot = (_rem360(post[0] - pre[0]), _rem360(post[1] - pre[1]))     # P396 turns the resample history
            span += [(v[4] + rot[0], v[5] + rot[1]) for v in here if v[0] < ol]
        shorts = [int(math.floor(x * 65536 / 360.0 + 0.5)) for x in (pitch, yaw)]
        if all(_short_span([s[k] for s in span], shorts[k]) for k in (0, 1)):
            status[c] = "joined"
            if tick:
                order.append(c)
                offs[c] = (mt * tick - frames[i][2], mt * tick - frames[i - 1][2])
        elif moved is None or bisect.bisect_right(mlines, lo) < bisect.bisect_left(mlines, hi):
            status[c] = "unknown"
        elif _set_at_send(moved, mlines, flines, i, shorts):
            status[c] = "unknown"
        else:
            status[c] = "contradicted"
    mid = {c: sum(offs[c]) / 2 for c in order}
    for k, c in enumerate(order):   # the clock: a send off its neighbours' offset moved
        near = sorted(mid[n] for n in order[max(k - CMDJOIN_NEIGH, 0):k + CMDJOIN_NEIGH + 1])
        med = near[len(near) // 2]
        x, z = offs[c]
        devs[c] = 0.0 if x <= med <= z else min(abs(x - med), abs(z - med))
        if devs[c] > CMDJOIN_LATE:
            status[c] = "late"
    counts = {}
    for s in status.values():
        counts[s] = counts.get(s, 0) + 1
    known = {c[0] for c in commands}
    r.info["cmdjoin_commands"] = len(status)
    for s in ("joined", "contradicted", "unknown", "unbounded", "late", "open"):
        r.info["cmdjoin_" + s] = counts.get(s, 0)
    r.info["cmdjoin_outside"] = len(known) - len(status)
    r.info["cmdjoin_unknown_labels"] = sum(1 for s in set(seqs)
                                           if s not in known and commands[0][0] <= s <= commands[-1][0])
    d = sorted(devs.values())
    if d:
        r.info["cmdjoin_clock_ms"] = [round(d[len(d) // 2] * 1000, 1), round(d[int(len(d) * 0.99)] * 1000, 1),
                                      round(d[-1] * 1000, 1)]
    return status


def check_identity(r, head, views, controller=False, unavailable=False,
                   angle_bases=None, angle_unbound=None, snaps=None):
    if not views:
        r.info["identity_blind"] = ("no view records to judge" if "sensitivity" in head
                                    else "pre-293 journal: no recorded angle identity")
        if "sensitivity" in head:
            r.note("no 'v' records, but the header carries Patch 293's scale "
                   "terms -- the journal was opened by a 293 engine and the "
                   "player never moved the mouse, or every frame was idle.")
        else:
            r.note("no 'v' records: pre-Patch-293 journal. The yaw identity is "
                   "NOT CHECKABLE from this file, and it cannot be recovered by "
                   "cross-checking the .view either -- the 'f' marker is written "
                   "only on a non-empty drain, so .hid frames are a subset of "
                   "rendered frames and the two cannot be aligned.")
        return

    r.info["view_records"] = len(views)

    missing = [k for k in ("sensitivity", "sensitivityscale", "m_yaw") if k not in head]
    if missing:
        r.fault("'v' records present but the header is missing %s -- a 293 "
                "engine always writes them together, so this file has been "
                "edited or assembled" % ", ".join(missing))
        return

    try:
        sens = float(head["sensitivity"])
        scale = float(head["sensitivityscale"])
        myaw = float(head["m_yaw"])
        mfilter = float(head.get("m_filter", "0"))
        maccel = float(head.get("m_accel", "0"))
    except ValueError:
        r.fault("a Patch 293 header scale term is not a number")
        return

    k = -myaw * sens * scale
    if math.isfinite(k):
        r.info["deg_per_count"] = abs(k)

    # Native cvar.value and model arithmetic are float32. Unknown captured
    # prefixes/legacy terms remain None; unusable numeric values are not zero.
    cache = {}
    model_bad = [False]

    def model_float(value):
        if value is None:
            return None
        try:
            value = struct.unpack("=f", struct.pack("=f", value))[0]
        except (OverflowError, struct.error):
            model_bad[0] = True
            return None
        if not math.isfinite(value):
            model_bad[0] = True
            return None
        return value

    def consts(v):
        ov = v[8]
        if id(ov) not in cache:
            def num(name, dflt=None):
                if name in ov:
                    try:
                        return model_float(q_atof(ov[name]))
                    except _NativeCharUnavailable:
                        if name in ("m_filter", "m_accel"):
                            return 1.0  # both native char modes are nonzero
                        model_bad[0] = True
                        return None
                s = head.get(name, dflt)
                try:
                    return None if s is None else model_float(float(s))
                except ValueError:
                    model_bad[0] = True
                    return None
            try:
                mf, ma = num("m_filter", "0"), num("m_accel", "0")
                if mf is None or ma is None or mf or ma:
                    cache[id(ov)] = (None, None, True)
                else:
                    s_ = model_float(num("sensitivity") * num("sensitivityscale"))
                    mp = num("m_pitch")
                    # .ival uses Q_atoi, not Python float-string semantics.
                    lir = ov["leftisright"] if "leftisright" in ov else head.get("leftisright", "0")
                    flip = -1.0 if q_atoi(lir) else 1.0
                    cache[id(ov)] = (model_float(-num("m_yaw") * s_) * flip,
                                     None if mp is None else model_float(mp * s_),
                                     False)
            except (TypeError, ValueError):
                cache[id(ov)] = (None, None, True)
        return cache[id(ov)]

    # Partition emitted v records by the path this reader actually takes.
    # A seed is not a judged endpoint; early gates are not measured zeroes.
    y_excl = r.info["identity_yaw_exclusions"] = {}
    p_excl = r.info["identity_pitch_exclusions"] = {}

    angle_bases = angle_bases or {}
    angle_unbound = set(angle_unbound or ())
    if head.get("anglecause") not in (None, "1"):
        y_excl["reader_profile_gate"] = p_excl["reader_profile_gate"] = len(views)
        r.info["identity_blind"] = "unsupported anglecause schema"
        return

    if unavailable:
        y_excl["reader_profile_gate"] = p_excl["reader_profile_gate"] = len(views)
        r.info["identity_blind"] = "unusable view observation"
        r.note("angle identity unavailable: an unusable view observation can "
               "poison the next baseline; no clean-angle judgement is made.")
        return

    if controller:
        y_excl["reader_profile_gate"] = p_excl["reader_profile_gate"] = len(views)
        r.info["identity_blind"] = "controller look is not in the recorded keyboard turn terms"
        r.note("controller assignment or axis records: this file does not carry "
               "the look mapping or initial persistent axis state needed to "
               "reconstruct controller turn. The angle identity is NOT checked; "
               "this is not a clean-angle verdict.")
        return

    # Preflight the model before publishing ANY surviving comparison. A late
    # unusable gain/product must not leave a healthy partial identity behind.
    for v in views:
        consts(v)
    if not model_bad[0]:
        for v in views:
            ky, kp, filtered = consts(v)
            if filtered or v[3] & (VF_STRAFE_X | VF_FREE):
                continue
            for gain, delta, term in ((ky, v[1], v[7]),
                                      (None if v[3] & VF_STRAFE_Y else kp,
                                       v[2], v[6])):
                if not gain or term is None:
                    continue
                delta, term = model_float(delta), model_float(term)
                if delta is not None and term is not None:
                    product = model_float(gain * delta)
                    if product is not None:
                        model_float(product + term)
    if model_bad[0]:
        r.fault("unusable numeric input-model constants or arithmetic; "
                "angle identity unavailable")
        r.info.pop("deg_per_count", None)
        y_excl["reader_profile_gate"] = p_excl["reader_profile_gate"] = len(views)
        r.info["identity_blind"] = "unusable numeric input model"
        r.note("no clean-angle or angle/count judgement is made from an "
               "unusable numeric model; independent counts joins are separate.")
        return

    if all(consts(v)[2] for v in views):
        y_excl["reader_profile_gate"] = p_excl["reader_profile_gate"] = len(views)
        r.info["identity_blind"] = "no plain-linear frames (m_filter/m_accel or unusable constants)"
        # Both are still deterministic functions of (dx, dy, frametime), so this
        # is a "not implemented here" rather than a "cannot be done" -- but
        # m_accel needs the frametime, which this file does not carry per frame.
        r.note("m_filter or m_accel on for every frame (header %g / %g; a 'c' "
               "may have turned one on) -- the yaw path is not the plain linear "
               "one and this tool does not model it, so the identity is NOT "
               "checked. A ranked run must pin both to 0." % (mfilter, maccel))
        return

    if all(consts(v)[0] == 0 for v in views if not consts(v)[2]):
        y_excl["reader_zero_yaw_gate"] = p_excl["reader_zero_yaw_gate"] = len(views)
        r.info["identity_blind"] = "zero yaw scale on all plain-linear frames"
        r.note("m_yaw*sensitivity is zero -- no yaw can be produced from counts, "
               "identity vacuous")
        return

    # Frames the identity does not govern, each for a stated reason.
    applicable = [v for v in views if not (v[3] & (VF_STRAFE_X | VF_FREE))]
    skipped = len(views) - len(applicable)
    if skipped:
        r.info["frames_not_governed"] = skipped
        y_excl["mode"] = p_excl["yaw_mode"] = skipped

    if len(applicable) < 2:
        if applicable:
            y_excl["reader_short_gate"] = p_excl["reader_short_gate"] = len(applicable)
        r.info["identity_blind"] = "fewer than two frames in a governed view mode"
        r.note("fewer than two governed frames -- nothing to test")
        return

    # THE TOLERANCE IS MAGNITUDE-SCALED, AND THE FIXED ONE WAS A BUG.
    #
    # It used to be a flat 2e-6, on the reasoning that the angle is printed at
    # %.6f so two half-steps is the resolution floor. That reasoning is right
    # about the PRINT and wrong about the VALUE: viewangles is a float32, whose
    # ulp at |yaw| = 180 is 1.526e-5 -- seven times the old epsilon. Differencing
    # two of them cannot be more exact than the type, so the old floor demanded
    # precision the engine could not physically carry.
    #
    # Measured on bhop_eazy 0004976_pb: 12,751 of the 22,844 frames this check
    # faulted on (55.8%) had NO turn key held at all and a residual whose maximum
    # was 2.30e-5 deg -- 0.0021 of a single mouse count. They were float32 ulps
    # being reported as evidence of a cheat.
    #
    # 2**-22 of |yaw| is about 1.5 ulp, i.e. 4.3e-5 at 180 deg, roughly twice the
    # worst residual actually observed on a clean run.
    def yaw_eps(a, b):
        return max(2e-6, max(abs(a), abs(b)) * (2.0 ** -22))

    # ------------------------------------------------------------------
    # THE PITCH IDENTITY -- the twin of the one below, and it was never checked.
    # ------------------------------------------------------------------
    # The engine applies the two axes in the same function with OPPOSITE SIGNS
    # (in_generic.c IN_MoveMouse):
    #
    #     viewanglechange[YAW]   -= m_yaw.value   * mouse_x;
    #     viewanglechange[PITCH] += m_pitch.value * mouse_y;
    #
    # and Patch 305 put the keyboard term for BOTH in the record (kpitch, kyaw),
    # with the engine's own reason recorded beside it:
    #
    #     BOTH AXES, though only yaw is broken today.  cl_pitchspeed defaults 0
    #     here, so the pitch term is always 0 on this configuration -- but it is
    #     a cvar, and a reader must not have to know its value to trust the pitch
    #     column.
    #
    # Two bytes a frame were paid for that column and nothing ever read them: a
    # rewrite that moves pitch alone produced no ghost and no violation, because
    # both rules were yaw-shaped.  m_pitch is 0.022 in the shipped default.cfg,
    # i.e. NOT the zero the engine comment assumed, so on this game the axis is
    # live and a pitch-only rewrite really does move the view.
    #
    # MEASURED over the tree's journals: every frame that breaks pitch also
    # breaks yaw (18 of 18), and all 18 are teleports -- 11 of them with mouse
    # counts behind them.  See WHOLE-ANGLE FRAMES below for what is accused.
    #
    # THE CLAMP.  CL_ClampPitch clamps the RESULT (cl_input.c) and the 'v' is
    # written after it, so the engine's gate abstains when last + pred leaves
    # [minpitch, maxpitch] (in_generic.c IN_Journal_CheckIdentity); this is that
    # gate.  The bound is serverinfo the file does not carry: default.cfg sets
    # +-89 and the engine's own default is -70/+80.  Guessing it wrong by
    # MODELLING the clamp produced 892 false pitch-only accusations on one honest
    # PB, so a frame that may have been clamped abstains, counted.
    def pitch_eps(a, b):
        return max(2e-6, max(abs(a), abs(b)) * (2.0 ** -22))

    PITCH_ENV = 89.0
    # P2170: what a clamped frame can show: the lobbies' 89 (default.cfg), the client's own 89.9 ceiling, the engine's
    # -70/+80. A frame the envelope test flags abstains only when its result sits on one of these, between where it
    # started and where its counts point; anything else is judged (before, any result abstained: a free pitch turn).
    PITCH_BOUNDS = (89.0, -89.0, 89.9, -89.9, 80.0, -70.0)     # signed: + is down (cl_maxpitch 80, cl_minpitch -70)

    def clamped(bp, pred, res):
        # ...or from a start already past the bound on its side: a set's angle comes over the wire rounded out (89
        # restores as 89.000244, 89.9 as 89.901123) and the client clamps it back (review A R2 G1)
        lo, hi = min(bp, bp + pred), max(bp, bp + pred)
        return (lo - 1e-4 <= res <= hi + 1e-4 or abs(res - bp) <= 1e-4 or
                (bp * res > 0 and 0 < abs(bp) - abs(res) <= 0.01)) \
            and any(abs(res - b) <= 1e-4 and (b > 0) == ((pred > 0) if pred else (bp > 0)) for b in PITCH_BOUNDS)
    hk = None
    if "m_pitch" in head:
        try:
            hk = float(head["m_pitch"]) * sens * scale
        except ValueError:
            hk = None

    # VF_STRAFE_Y is not in the `applicable` mask above, and it must not be:
    # those frames still govern yaw.  It means "counts went to forwardmove, not
    # pitch" (IN_MoveMouse's strafe_y branch), so it is a pitch-only exclusion.
    # Measured 0 such frames across the corpus -- nothing here is being rescued by
    # it today -- but a player with +strafe bound would be accused without it.
    gov_pitch = [v for v in applicable
                 if not (v[3] & VF_STRAFE_Y) and v[6] is not None]
    pitch_mode = sum(bool(v[3] & VF_STRAFE_Y) for v in applicable)
    missing_pitch = len(applicable) - pitch_mode - len(gov_pitch)
    if pitch_mode:
        p_excl["pitch_mode"] = pitch_mode
    if missing_pitch:
        p_excl["missing_pitch_term"] = missing_pitch
    r.info["identity_pitch_frames"] = max(0, len(gov_pitch) - 1)
    pitch_live = len(gov_pitch) >= 2 and any(
        consts(v)[1] and not consts(v)[2] for v in gov_pitch[1:])

    pviolations = []
    presid, yresid = {}, {}     # P1865: what a broken frame's counts do not explain, per axis
    pghost = []         # pitch moved with nothing recorded behind it
    p_judged = set()    # lines whose pitch was compared, held or not
    p_abst = 0          # clamp or constants: counted, never judged
    if not pitch_live:
        if gov_pitch:
            p_excl["inactive_pitch_gate"] = len(gov_pitch)
        if hk is None:
            r.note("no usable m_pitch in the header -- the PITCH identity is not "
                   "checkable from this file. Only yaw was checked.")
        elif hk == 0:
            r.note("m_pitch*sensitivity is zero -- no pitch can be produced from "
                   "counts, so the pitch identity is vacuous and was not checked")
        # else pre-305 (no kpitch column): ABSENT IS NOT ZERO, and the yaw note
        # below already says the file cannot settle this.
    else:
        p_excl["seed"] = 1
        for idx in range(1, len(gov_pitch)):
            p, c = gov_pitch[idx - 1], gov_pitch[idx]
            _ky, kpt, filt = consts(c)
            if filt or not kpt:
                p_abst += 1
                why = "profile" if filt else "zero_scale"
                p_excl[why] = p_excl.get(why, 0) + 1
                continue
            baseline = angle_bases.get(c[0])
            if c[0] in angle_unbound or (baseline and baseline[2] != p[0]):
                angle_unbound.add(c[0])
                p_abst += 1
                p_excl["angle_source"] = p_excl.get("angle_source", 0) + 1
                continue
            bp = baseline[0] if baseline else p[4]
            pred = kpt * c[2] + c[6]
            if (abs(bp) > V_PITCH_MAX or abs(c[4]) > V_PITCH_MAX or
                    (pred > PITCH_ENV - bp or pred < -PITCH_ENV - bp) and clamped(bp, pred, c[4])):
                p_abst += 1     # the clamp may have truncated it: not governed
                p_excl["clamp"] = p_excl.get("clamp", 0) + 1
                continue
            p_judged.add(c[0])
            dpitch = c[4] - bp
            if dpitch > 180.0:
                dpitch -= 360.0
            elif dpitch < -180.0:
                dpitch += 360.0
            err = abs(dpitch - pred)
            if err > pitch_eps(bp, c[4]) + abs(pred) * 1e-6:
                presid[c[0]] = dpitch - pred
                if c[2] == 0 and c[6] == 0.0:
                    pghost.append((c[0], dpitch))
                else:
                    pviolations.append((c[0], c[2], dpitch, pred, err))
    r.info["identity_pitch_not_governed"] = (
        (len(applicable) - len(gov_pitch)) + p_abst)

    # Pre-305 files carry no keyboard term, and ABSENT IS NOT ZERO. Treating a
    # missing column as 0 would re-create the very false positive Patch 305 was
    # written to remove, so those files get a note instead of a fault.
    have_kbd = all(v[7] is not None for v in applicable)

    violations = []
    ghost = []          # yaw moved with nothing recorded behind it
    y_judged = set()
    y_abst = 0
    y_excl["seed"] = 1
    for idx in range(1, len(applicable)):
        p, c = applicable[idx - 1], applicable[idx]
        kyw, _kp, filt = consts(c)
        if filt or not kyw:
            y_abst += 1
            why = "profile" if filt else "zero_scale"
            y_excl[why] = y_excl.get(why, 0) + 1
            continue
        baseline = angle_bases.get(c[0])
        if c[0] in angle_unbound or (baseline and baseline[2] != p[0]):
            angle_unbound.add(c[0])
            y_abst += 1
            y_excl["angle_source"] = y_excl.get("angle_source", 0) + 1
            continue
        by = baseline[1] if baseline else p[5]
        y_judged.add(c[0])
        dyaw = c[5] - by
        if dyaw > 180.0:
            dyaw -= 360.0
        elif dyaw < -180.0:
            dyaw += 360.0
        kyaw = c[7] if c[7] is not None else 0.0
        pred = kyw * c[1] + kyaw
        err = abs(dyaw - pred)
        if err > yaw_eps(by, c[5]) + abs(pred) * 1e-6:
            yresid[c[0]] = dyaw - pred
            if c[1] == 0 and kyaw == 0.0:
                ghost.append((c[0], dyaw))
            else:
                violations.append((c[0], c[1], dyaw, pred, err))
    if y_abst:
        r.info["frames_not_governed"] = skipped + y_abst

    # WHOLE-ANGLE FRAMES.  A server angle set (every teleport, which sets pitch
    # and yaw) breaks both axes, with or without counts on the frame, and so does
    # a rewrite of the whole view angle: this file cannot tell them apart.  So a
    # break is ACCUSED only on one axis with the other judged and held; anything
    # else that broke is UNRESOLVED -- counted and noted, never a fault.  The four
    # per-axis counts stay raw, as the engine's counters count them.
    yb = set(v[0] for v in violations) | set(v[0] for v in ghost)
    pb = set(v[0] for v in pviolations) | set(v[0] for v in pghost)
    if snaps is not None:   # P1865: a judged axis that held explained everything; an unjudged one is unknown
        for line in set(presid) | set(yresid):
            snaps[line] = (presid.get(line, 0.0 if line in p_judged else None),
                           yresid.get(line, 0.0 if line in y_judged else None))
    whole = yb & pb
    yaw_bad = [v for v in violations if have_kbd and v[0] not in pb
               and (not pitch_live or v[0] in p_judged)]
    pitch_bad = [v for v in pviolations if v[0] not in yb and v[0] in y_judged]
    hidden = [v[0] for v in violations if have_kbd and v[0] not in pb
              and pitch_live and v[0] not in p_judged] + \
             [v[0] for v in pviolations if v[0] not in yb and v[0] not in y_judged]
    unresolved = ((yb | pb) - set(v[0] for v in yaw_bad + pitch_bad)) | angle_unbound
    if angle_unbound:
        r.note("%d input interval(s) have an unbound view baseline; no server-angle "
               "or clean-angle attribution is made for them." % len(angle_unbound))

    r.info["identity_frames"] = len(applicable) - 1
    r.info["identity_violations"] = len(violations)
    r.info["identity_pitch_violations"] = len(pviolations)
    # Both ghost counts PUBLISHED, not only noted, so a caller can aggregate them.
    r.info["identity_ghosts"] = len(ghost)
    r.info["identity_pitch_ghosts"] = len(pghost)
    r.info["identity_whole"] = len(whole)
    r.info["identity_unresolved"] = len(unresolved)
    streak = longest_streak = unresolved_runs = 0
    # Follow v-record order, not source-line adjacency: event records can sit
    # between frames. Ordinary and ungoverned frames both break continuity.
    for v in views:
        if v[0] in unresolved:
            if not streak:
                unresolved_runs += 1
            streak += 1
            longest_streak = max(longest_streak, streak)
        else:
            streak = 0
    r.info["identity_unresolved_runs"] = unresolved_runs
    r.info["identity_unresolved_longest"] = longest_streak
    r.info["identity_judged"] = len(y_judged | p_judged)
    # A journal whose judged frames carry no counts tested only the keyboard
    # term: a run turned from the console holds on every frame (review of
    # 9c672d1).  Never OK, never guilty.
    judged = y_judged | p_judged
    if not judged:
        r.info["identity_blind"] = "no transition judgeable with recorded scales and pitch limits"
    # Coverage is a measurement, not a minimum-input policy. Count only the
    # axis actually judged; +strafe can route the other axis to movement.
    mouse_lines = {v[0] for v in views
                   if (v[0] in y_judged and v[1])
                   or (v[0] in p_judged and v[2])}
    r.info["identity_mouse_frames"] = len(mouse_lines)
    r.info["identity_no_mouse_frames"] = len(judged - mouse_lines)
    r.info["identity_mouse_pct"] = 100.0 * len(mouse_lines) / len(judged) if judged else 0.0
    gap = longest_gap = 0
    for v in views:
        if v[0] in judged and v[0] not in mouse_lines:
            gap += 1
            longest_gap = max(longest_gap, gap)
        else:
            gap = 0
    r.info["identity_no_mouse_longest"] = longest_gap
    # The union above can hide one silent axis behind the other's counts.
    # These denominators describe comparisons performed, not a new OK gate.
    for axis, lines, column in (("yaw", y_judged, 1), ("pitch", p_judged, 2)):
        mouse = {v[0] for v in views if v[0] in lines and v[column]}
        prefix = "identity_%s_" % axis
        r.info[prefix + "judged"] = len(lines)
        r.info[prefix + "mouse_frames"] = len(mouse)
        r.info[prefix + "no_mouse_frames"] = len(lines - mouse)
        r.info[prefix + "mouse_pct"] = 100.0 * len(mouse) / len(lines) if lines else 0.0
        gap = longest_gap = 0
        for v in views:
            if v[0] in lines and v[0] not in mouse:
                gap += 1
                longest_gap = max(longest_gap, gap)
            else:
                gap = 0
        r.info[prefix + "no_mouse_longest"] = longest_gap
    if judged and not any(c[1] or c[2] for c in applicable[1:] if c[0] in judged):
        r.info.setdefault("identity_blind", "no judged frame carried a mouse count")

    # P2170: a journal whose scale or sign changed mid-journal, or that shows a view past pitch 90, is judged frame
    # by frame as before (its faults stand) but never reads clean: one `c` record around a frame lets any counts
    # make any turn, and a pitch past 90 frees the next frame's pitch (the clamp gate). Fleet, 6 Dec: 1 and 2 of
    # 541 journals.
    if any(set(v[8]) - {"sensitivityscale"} for v in views):
        r.info.setdefault("identity_blind", "the input scale or sign changed during the journal")
    elif any(v[8] for v in views):      # P2712: the client's word, so never a clean reading either
        r.info.setdefault("identity_blind", "the player used a scope during the journal")
    if any(abs(v[4]) >= V_PITCH_MAX for v in views):
        r.info.setdefault("identity_blind", "a view at or past pitch %g" % V_PITCH_MAX)
    # ...and so does a gain no mouse setting makes (|deg per count| past GAIN_MAX: a fraction of a count would turn
    # degrees under the counts join's floor), a pitch the identity never judged moving, or the journal's first view
    # not being the judged chain's start.
    if any(v[7] is None for v in views) and any(v[7] is not None for v in views):
        r.info.setdefault("identity_blind", "views in both the old and the current form")
    gains = [abs(x) for v in views for x in consts(v)[:2] if x]
    if (abs(k) if math.isfinite(k) else 0) > GAIN_MAX or any(g > GAIN_MAX for g in gains):
        r.info.setdefault("identity_blind", "a gain past %g deg per count" % GAIN_MAX)
    if not pitch_live and any(abs(c[4] - p[4]) > 1e-6 for p, c in zip(applicable, applicable[1:])):
        r.info.setdefault("identity_blind", "the pitch moved and this journal judges no pitch")
    if applicable and any(abs(v[4] - applicable[0][4]) > 1e-6 or abs(v[5] - applicable[0][5]) > 1e-6
                          for v in views[:views.index(applicable[0])]):
        r.info.setdefault("identity_blind", "the view moved before the first governed frame")
    if gov_pitch and any(abs(v[4] - gov_pitch[0][4]) > 1e-6 for v in views[:views.index(gov_pitch[0])]):
        r.info.setdefault("identity_blind", "the pitch moved before the first frame that governs it")
    # ...and so does one whose view moved on a frame the identity does not govern (free cursor, +strafe): the next
    # judged frame is measured from the last judged one, so a turn there and back would never be seen (fleet: 4).
    if any((c[3] & (VF_STRAFE_X | VF_FREE) and (abs(c[4] - p[4]) > 1e-6 or abs(c[5] - p[5]) > 1e-6)) or
           (c[3] & VF_STRAFE_Y and abs(c[4] - p[4]) > 1e-6) for p, c in zip(views, views[1:])):
        r.info.setdefault("identity_blind", "the view moved on a frame the identity does not govern")

    if whole:
        r.note("%d frame(s) moved BOTH axes by something other than their recorded "
               "causes (first at line %d). A server angle set can do that, as can "
               "a rewrite of the whole view angle; this file cannot tell them "
               "apart, so they are unresolved, not faulted. The .rec's warp records "
               "can corroborate server body events, but cannot uniquely attribute "
               "a client angle change." % (len(whole), min(whole)))
    if hidden:
        r.note("%d frame(s) broke one axis while the other was not governed on "
               "that frame (the pitch clamp, +strafe, or a constant that left it "
               "vacuous), so a whole-angle event cannot be ruled out (first at line "
               "%d): unresolved, not faulted." % (len(hidden), min(hidden)))

    # The pitch verdict.  pitch_bad is only frames where yaw was judged and held.
    pg_only = [g for g in pghost if g[0] not in whole]
    if pitch_bad:
        worst = max(pitch_bad, key=lambda v: v[4])
        r.fault("PITCH IDENTITY BROKEN on %d of %d judged frames. The pitch did "
                "not come from the counts OR the recorded keyboard term, and the "
                "yaw held on those frames, so this is not a whole-angle event. "
                "Worst: line %d, %g counts should give %.6f deg, file says %.6f "
                "(off by %.6f)."
                % (len(pitch_bad), len(p_judged),
                   worst[0], worst[1], worst[3], worst[2], worst[4]))
    elif pitch_live:
        if pb:
            r.info["identity_pitch"] = ("holds on %d of %d judged frames; %d "
                                        "unresolved (see the notes)"
                                        % (len(p_judged) - len(pb), len(p_judged),
                                           len(pb)))
        else:
            r.info["identity_pitch"] = ("exact on all %d judged frames "
                                        "(mouse + recorded keyboard term)%s"
                                        % (len(p_judged), "; %d not judged" % p_abst
                                           if p_abst else ""))
    if pg_only:
        # A note and not a fault, matching yaw: a server angle set and an
        # injected turn look identical from inside this file.
        r.note("%d frame(s) where the PITCH moved with zero mouse counts AND "
               "zero recorded keyboard term (first at line %d). The engine "
               "recorded no cause for that motion. A server angle set looks "
               "like this and so does an injected turn -- corroborate against "
               "the .rec before concluding either." % (len(pg_only), pg_only[0][0]))

    # Review of 692503c: "exact on all 59" was printed over 9 judged frames.
    y_not = ("; %d not judged (m_filter, m_accel or a zero constant)" % y_abst
             if y_abst else "")
    yg_only = [g for g in ghost if g[0] not in whole]
    if yg_only and not have_kbd:
        # On a pre-305 file a "ghost" is almost certainly just keyboard turn.
        # Measured on 0004976_pb: 1,938 ghost frames, and 100% of them fell
        # inside a +left or +right hold -- 0 under neither. Calling those
        # suspicious would be calling the prestrafe suspicious.
        r.note("%d frame(s) where the yaw moved with zero mouse counts (first at "
               "line %d). On a pre-305 file this is EXPECTED and not a finding: "
               "+left/+right are default binds and their contribution was not "
               "recorded, so it cannot be told from an injected turn here. "
               "Patch 305 separates the two." % (len(yg_only), yg_only[0][0]))
    elif yg_only:
        # Post-305 this MEANS something: the engine recorded the keyboard term
        # and it was zero, so the angle moved with nothing accounted for.
        r.note("%d frame(s) where the yaw moved with ZERO mouse counts AND zero "
               "recorded keyboard turn (first at line %d). The engine recorded "
               "no cause for that motion. A server angle set looks like this and "
               "so does an injected turn -- corroborate against the .rec before "
               "concluding either." % (len(yg_only), yg_only[0][0]))

    if violations and not have_kbd:
        # PRE-305 FILE. The engine did not record the keyboard turn, so a
        # residual here is unattributable: +left/+right are SHIPPED DEFAULT BINDS
        # (default.cfg:794,805) and the prestrafe this game is built around is
        # performed with them, so on a real run most of these are legitimate
        # play. Measured on 0004976_pb: 10,093 of 10,093 non-noise residuals fell
        # inside a +left or +right hold, with the sign matching CL_AdjustAngles
        # 8,433 times out of 8,437. Faulting here would accuse the player of the
        # game's own core mechanic.
        r.note("identity unresolved on %d of %d governed frames, and this file "
               "CANNOT SETTLE IT: it is pre-305, so the non-mouse angle change "
               "(+left/+right, in_rotate) was never recorded. Those keys are "
               "default binds and the prestrafe uses them, so a residual here is "
               "not evidence of anything. Re-record on engine patch 305 or later "
               "to make this checkable."
               % (len(violations), len(applicable) - 1))
    elif yaw_bad:
        worst = max(yaw_bad, key=lambda v: v[4])
        r.fault("YAW IDENTITY BROKEN on %d of %d judged frames. The angle did "
                "not come from the counts OR the recorded keyboard turn, and the "
                "pitch held on those frames (or this file has no pitch identity), "
                "so this is not a whole-angle event. Worst: line %d, %g counts "
                "should give %.6f deg, file says %.6f (off by %.6f)."
                % (len(yaw_bad), len(y_judged),
                   worst[0], worst[1], worst[3], worst[2], worst[4]))
    elif yb:
        # "exact on all N" WHILE N FRAMES HAVE NO RECORDED CAUSE IS A CONTRADICTION,
        # and it printed exactly that during the Patch 305 falsifier: the zeroed
        # control reported "exact on all 150" and "150 frames with no recorded
        # cause" in the same block, about the same 150 frames.  Unresolved frames
        # must not be silently counted as passes.
        r.info["identity"] = ("holds on the %d judged frame(s) with a recorded "
                              "cause; %d frame(s) unresolved (see the notes)"
                              % (len(y_judged) - len(yb), len(yb)))
    elif have_kbd:
        r.info["identity"] = ("exact on all %d judged frames (mouse + recorded "
                              "keyboard turn)%s" % (len(y_judged), y_not))
    else:
        r.info["identity"] = "exact on all %d judged frames%s" % (len(y_judged), y_not)


# P1872: THE VIEW ANCHOR.  The .view is written by the player's own game, so no rule over the .view and the .rec
# alone can tell a frame the player saw from one drawn to match an altered sent angle.  The journal records every
# angle the view held at an input frame ('v' is written whenever anything moved or the angle changed) and, with
# anglecause, the angle at the start of the frame when something set it in between (anglebaseline) and each
# operation's result (angleop).  view_anchor() extracts exactly those, for reccheck.journal_anchor().
ANCHOR_MAX = 4000000        # angle or `f` records held; past it the anchor is unusable, never a partial one
_ANCHOR_LABEL = 2 ** 31     # `f` prints cl.movesequence with %i


TICK_SLOT_MAX = 32          # engine CL_SendCmd: slots a frame may send (`most`)


def tick_slot_fields(tok):
    """P2280: a 'tk' line's words -> (frame, seq, n, slot, framems, fmsum, lag, aimed, fp, fy, tp, ty), or None if the
    engine cannot have written it (dt 0, %u/%i integers, finite numbers, angles in the views' range)."""
    if len(tok) != 14 or tok[0] != "tk" or tok[1] != "0":
        return None
    try:
        ints = [_angle_uint(tok[2], 32)] + [int(x) for x in tok[3:5]] + [int(tok[9])]
        if not all(x.lstrip("-").isdigit() and x.isascii() for x in tok[3:5] + [tok[9]]):
            return None
        nums = [float(x) for x in tok[5:9] + tok[10:14]]
    except (ValueError, TypeError):
        return None
    frame, seq, n, aimed = ints
    slot, framems, fmsum, lag, fp, fy, tp, ty = nums
    if not all(math.isfinite(x) for x in nums) or not 1 <= n <= TICK_SLOT_MAX or aimed not in (0, 1, 2) or \
            not 0 < seq < _ANCHOR_LABEL or not 1 <= slot <= 1000 or framems < 0 or fmsum < 0 or abs(lag) > 1e9 or \
            not all(abs(x) <= V_YAW_MAX for x in (fp, fy, tp, ty)):
        return None
    return frame, seq, n, slot, framems, fmsum, lag, aimed, fp, fy, tp, ty


def tick_state_fields(tok):
    """P2280: a 'tkon' line's words -> (state, seq, frame), or None."""
    if len(tok) != 5 or tok[0] != "tkon" or tok[1] != "0" or tok[2] not in ("0", "1") or \
            not (tok[3].isascii() and tok[3].isdigit() and len(tok[3]) <= 10) or int(tok[3]) >= _ANCHOR_LABEL:
        return None
    try:
        frame = _angle_uint(tok[4], 32)
    except (ValueError, TypeError):
        return None
    return int(tok[2]), int(tok[3]), frame


class ViewAnchor:
    """Angle records in the order the client's view held them, each with `lo`/`hi`: the command numbers of the last
    `f` before it and of the first `f` after it (cl.movesequence never decreases, so the frame that wrote it was
    building a command in [lo, hi]).  `why` is None when usable, else why nothing may be judged from it.
    P2280: `ticks` holds the 'tk' records (tick_slot_fields, then the pose of the last `v` before it, or None) whatever
    `why` says, `tkons` the 'tkon' records ((state, seq, frame) in order), `fseqs` every `f` command number; `tickwhy`
    is None when they are usable, and `tickbad` says a record the engine cannot have written stopped them (not a size
    cap); `nbytes` the file's size."""

    def __init__(self):
        self.pitch, self.yaw = array.array("d"), array.array("d")
        self.lo, self.hi = array.array("q"), array.array("q")
        self.first = self.last = None   # the first and last `f` command number
        self.anglecause = False
        self.ended = False          # closed by its `end` (after the sidecar), not cut short or truncated
        self.why = None
        self.ticks = []
        self.tkons = []
        self.tickwhy = None
        self.fseqs = []
        self.truncated = False      # P2280: the engine's size cap ended it (`truncated`), not tampering
        self.nbytes = 0
        self.tickbad = False


def view_anchor(data):
    """Bytes of a .hid -> ViewAnchor.  Never raises on content: a record this needs that does not parse makes the
    whole anchor unusable (the journal's own check faults the record), never a partial one."""
    a = ViewAnchor()
    a.nbytes = len(data)
    text = io.StringIO(data.decode("utf-8", errors="replace"), newline=None)
    if text.readline().split() != ["FTESURF-HID", "1"]:
        a.why = a.tickwhy = "not a version 1 journal"
        a.tickbad = True
        return a
    for line in text:
        t = line.split()
        if t and t[0] == "begin":
            break
        if t and t[0] == "anglecause":
            a.anglecause = t[1:] == ["1"]
    else:
        a.why = a.tickwhy = "the journal has no 'begin'"
        a.tickbad = True
        return a
    lpos, lval = array.array("q"), array.array("q")     # per `f`: the records held before it, its command number
    nv = 0
    lastv = None        # P2280: the last `v` pose, attached to each `tk`
    base = None         # an anglebaseline waiting for its angleend
    vlast = False       # the last record held is a `v`
    for n, line in enumerate(text):
        t = line.split()
        if not t:
            continue
        k = t[0]
        if k in ("end", "truncated"):
            a.ended = k == "end"
            a.truncated = k == "truncated"
            break
        if k == "tk":
            tk = tick_slot_fields(t)
            if tk is None:
                a.tickwhy = a.tickwhy or "body line %d: an unusable 'tk' record" % (n + 1)
                a.tickbad = True
            elif a.ticks and tk[1] < a.ticks[-1][1] + a.ticks[-1][2]:
                a.tickwhy = a.tickwhy or "body line %d: a 'tk' record's commands overlap the previous one's" % (n + 1)
                a.tickbad = True
            elif len(a.ticks) < ANCHOR_MAX:
                a.ticks.append(tk + (lastv,))
            else:
                a.tickwhy = a.tickwhy or "more than %d 'tk' records" % ANCHOR_MAX
            continue
        if k == "tkon":
            st = tick_state_fields(t)
            if st is None:
                a.tickwhy = a.tickwhy or "body line %d: an unusable 'tkon' record" % (n + 1)
                a.tickbad = True
            elif len(a.tkons) < ANCHOR_MAX:
                a.tkons.append(st)
            else:
                a.tickwhy = a.tickwhy or "more than %d 'tkon' records" % ANCHOR_MAX
            continue
        try:
            if k == "f":
                if len(t) != 4 or not t[3].lstrip("-").isdigit() or not t[3].isascii():
                    raise ValueError
                q = int(t[3])
                if abs(q) >= _ANCHOR_LABEL:
                    raise ValueError
                if a.last is not None and q < a.last:
                    a.why = "the journal's command numbers go backwards"
                    a.tickwhy = a.tickwhy or a.why
                    a.tickbad = True
                    return a
                a.fseqs.append(q)
                lpos.append(len(a.pitch))
                lval.append(q)
                a.last = q
                if a.first is None:
                    a.first = q
                if len(lpos) > ANCHOR_MAX:
                    a.why = a.tickwhy = "more than %d records" % ANCHOR_MAX
                    return a
                continue
            if k == "v":
                if len(t) not in (7, 9):
                    raise ValueError
                pose = (float(t[5]), float(t[6]))
                if not all(math.isfinite(x) and abs(x) <= V_YAW_MAX for x in pose):
                    raise ValueError
                nv += 1
                lastv = pose
            elif k == "anglebaseline":
                if len(t) != 6:
                    raise ValueError
                base = (t[2], _angle_pose(t[3:6]))
                continue
            elif k == "angleend":
                if len(t) != 7 or base is None or base[0] != t[2]:
                    raise ValueError
                ordinal = _angle_uint(t[6])
                pose, base, k = base[1], None, "anglebaseline"
                if ordinal and vlast and ordinal == nv:
                    # Written after its own frame's v, but the angle the frame STARTED from: put it before that v.
                    p, y, lo = a.pitch.pop(), a.yaw.pop(), a.lo.pop()
                    a.pitch.append(pose[0])
                    a.yaw.append(pose[1])
                    a.lo.append(lo)
                    pose, k = (p, y), "v"
            elif k == "angleop":
                if len(t) not in (15, 16):
                    raise ValueError
                pre, pose = _angle_pose(t[8:11]), _angle_pose(t[11:14])
                a.pitch.append(pre[0])      # the angle it turned from, then its result
                a.yaw.append(pre[1])
                a.lo.append(a.last if a.last is not None else -1)
            else:
                continue
        except ValueError:
            # P2280: a reader that stops here has not seen the rest: the tick rule must not read it as cut short
            a.why = a.tickwhy = "body line %d: an unusable %r record" % (n + 1, k)
            a.tickbad = True
            return a
        a.pitch.append(pose[0])
        a.yaw.append(pose[1])
        a.lo.append(a.last if a.last is not None else -1)
        vlast = k == "v"
        if len(a.pitch) > ANCHOR_MAX:
            a.why = a.tickwhy = "more than %d records" % ANCHOR_MAX
            return a
    if base is not None:
        a.why = "an anglebaseline without its angleend"
    elif not nv:
        a.why = "no 'v' records (no recorded view angles)"
    elif not lpos:
        a.why = "no 'f' record (no command numbers)"
    if a.why:
        return a
    j, top = 0, 2 ** 62
    for i in range(len(a.pitch)):
        while j < len(lpos) and lpos[j] <= i:
            j += 1
        a.hi.append(lval[j] if j < len(lpos) else top)
    return a


def cross_check(hid, viewpath):
    """Does the .hid agree with the .view sitting next to it?"""
    if not os.path.exists(viewpath):
        return
    with open(viewpath, "r", encoding="utf-8", errors="replace") as f:
        lines = [l.rstrip("\n").rstrip("\r") for l in f]
    if not lines or not lines[0].startswith("FTESURF-VIEW"):
        return

    head = {}
    i = 1
    while i < len(lines) and lines[i].strip() != "begin":
        p = lines[i].split(None, 1)
        if p:
            head[p[0]] = p[1] if len(p) > 1 else ""
        i += 1
    i += 1

    frames = []
    for s in lines[i:]:
        t = s.split()
        if len(t) == 6:
            try:
                frames.append([float(x) for x in t])
            except ValueError:
                pass
    if not frames:
        return

    # The .view's own claim about whether a journal was taken.  A .hid beside a
    # sidecar that says hid 0 means the two files disagree about the run they
    # both describe, which is worse than either being wrong alone.
    if "hid" in head:
        hid.info["view_hid"] = head["hid"]
        if head["hid"].strip() == "0":
            hid.fault("the .view beside this journal says 'hid 0' -- the sidecar "
                      "claims no journal was taken for this run, and here one is")

    vseq = [f[1] for f in frames]
    hid.info["view_movesequence"] = "%d..%d" % (int(min(vseq)), int(max(vseq)))
    if "movesequence" in hid.info:
        lo, hi = (int(x) for x in hid.info["movesequence"].split(".."))
        if hi < min(vseq) or lo > max(vseq):
            hid.fault("the journal's movesequence range %s does not overlap the "
                      "sidecar's %s -- these are two different runs"
                      % (hid.info["movesequence"], hid.info["view_movesequence"]))

    # THE START GAP, measured rather than assumed.  Rec_HidBegin issues its
    # in_journal_begin through localcmd, which the Cbuf runs on the NEXT frame --
    # after that frame's IN_Commands has already drained.  So the journal starts
    # about two video frames after the sidecar.  Reported, not faulted: it is a
    # known and documented cost, and the number is the useful part (~6 ms at 300
    # fps, ~500 ms at a headless 4 fps).
    if "first_frame_at" in hid.info and hid.info["first_frame_at"] is not None:
        # Both are seconds from their own zero, so only the SHAPE is comparable;
        # the .view's cltime zero is the map load, the .hid's base is the run.
        # What is comparable is duration, and a journal covering more wall time
        # than the sidecar means it was left open across something.
        vspan = frames[-1][0] - frames[0][0]
        hid.info["view_span"] = vspan
        if "time" in hid.info and hid.info["time"] > vspan + 1.0:
            hid.note("the journal covers %.2fs against the sidecar's %.2fs. More "
                     "than a frame or two of difference means it stayed open "
                     "across a save/load splice -- check the marks."
                     % (hid.info["time"], vspan))


def emit(r, verbose):
    tag = "ok  " if r.ok else "FAIL"
    print("%s %s" % (tag, os.path.basename(r.path)))
    if verbose or not r.ok:
        # THIS LIST IS AN ORDERING, NOT A FILTER, AND THAT DISTINCTION IS A BUG
        # FIX. It used to be a filter, and it silently swallowed two separate
        # features: Patch 301's 'rawmice'/'rawkbds' (the raw-input grant was
        # checked and then never shown) and Patch 293's 'identity' (a PASSING
        # identity check printed nothing at all, so the only way to see the check
        # existed was to break it). Both were invisible for the same reason, and
        # in both cases the falsifier still passed because faults print
        # unconditionally -- so nothing ever pointed at the omission.
        #
        # Anything not named here now prints after the ordered keys instead of
        # vanishing. A reporter that can silently drop a result is the wrong
        # shape for a tool whose whole job is to report results.
        ORDER = ("version", "map", "rawinput", "rawkbd", "rawmice", "rawkbds",
                 "input_backend",
                 "synth", "synth_source", "devices", "devices_resolved", "identity",
                 "identity_frames", "identity_violations", "frames_not_governed",
                 "time", "events", "frames", "dropped", "hidden",
                 "render_cvars", "render_changes", "key_devids", "mouse_button_devids", "key_attribution", "pointer_attribution", "key_presses", "key_repeats", "key_repeat_pct",
                 "orphan_releases", "injected", "unenum", "legacy_presses",
                 "legacy_path", "nolegacy_at_start", "nolegacy_changes", "marks",
                 # Patch 416, listed in the same edit as the code that assigns
                 # it -- reccheck.py's tuple swallowed four fields that way.
                 "nonce",
                 "truncated_at", "frame_rate", "events_per_sec",
                 "events_per_frame", "movesequence", "view_movesequence",
                 "view_hid", "view_span")

        def show(k):
            v = r.info[k]
            if isinstance(v, float):
                print("       %-20s %.4f" % (k, v))
            else:
                print("       %-20s %s" % (k, v))

        for k in ORDER:
            if k in r.info:
                show(k)
        for k in sorted(r.info):
            if k not in ORDER:
                show(k)
    for m in r.faults:
        print("       FAULT  %s" % m)
    if verbose or not r.ok:
        for m in r.notes:
            print("       note   %s" % m)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("files", nargs="*")
    ap.add_argument("--verbose", "-v", action="store_true")
    args = ap.parse_args()

    paths = args.files
    if not paths:
        # Build 23's data/runs/<map>/<leg>/ first, then the old flat layout --
        # both, so a tree that has not been through tools/migrate_runs.py is
        # still swept rather than silently reported clean because it is empty.
        paths = sorted(glob.glob(os.path.join(RUNS, "*", "*", "*.hid")) +
                       glob.glob(os.path.join(RUNS, "*.hid")))
        if not paths:
            print("no .hid files in %s" % RUNS)
            return 0

    bad = 0
    for p in paths:
        if not os.path.exists(p):
            print("FAIL %s -- no such file" % p)
            bad += 1
            continue
        r = check_hid(p, args.verbose)
        cross_check(r, os.path.splitext(p)[0] + ".view")
        emit(r, args.verbose)
        if not r.ok:
            bad += 1

    print("\n%d file(s), %d with faults" % (len(paths), bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
