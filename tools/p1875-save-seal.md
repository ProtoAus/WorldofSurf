# P1875: a save's state appears whole, and names the rows it confirmed

Claim: tools/p1875-claim.md. QC only (server progs); no engine, pin, recording-format, client or menu change.

## Problem

P969 reads a buffered prefix back row by row and records `recprefixok`, but a cold load of a confirmed save
only checked the row count, so any other file with the same count attached (a splice from another save, or a
later edit). state.txt was rewritten in place, so a crash could leave it torn. Multi-Session cleared the P969
key: a buffered slot attached a run.rec of any length, and a streamed slot's copy checked only that the file
had at least its stated lines.

## Change

- `SV_SaveWriteState` writes a temp state (`state.tmp`; `state.p<port>.tmp` on a lobby, whose 12 processes share
  data/saves) and renames it over state.txt after the prefix and the state readback (`SL_StatePlace`). POSIX
  rename replaces; Windows renames do not (CRT rename on the dedicated server, MoveFileW in the client), so a
  failed first rename moves the old state aside, renames the new one in and puts the old one back if that
  fails. An unconfirmed prefix still places its state (recprefixok 0, no seal): P969's warm rewinds are kept.
- A crash between those two renames leaves the old state at `state.old` (`state.p<port>.old`); the save scan
  and every state read put it back as state.txt first, and it gets the same checks. Beside a state.txt it is
  superseded and removed; a delete removes it too. Existence is asked of the directory (search_begin), not
  fopen's name hash, which can predate another lobby's newer state.txt.
- `recdigest <sha256 hex>`: a chain over the prefix rows, seed `SHA256("FTESURF-RECDIGEST 1")`, then
  `H = SHA256(H "\n" row)` per row. SV_RecPut extends it as each row is written, buffered or streamed
  (`rec_dg`, keyed to the recording's serial and warm-rewind generation). A save records the running value
  beside `recprefixok 1` (P969's row compare proves the file equals memory); a warm rewind takes the save's
  key as the chain at its mark. Checkpoints every 4096 rows (`rec_dg_cp`, one string each) let a warm cut
  with no key (a rewind "go", an unconfirmed or older save) re-anchor by hashing fewer than 4096 rows from
  memory. Rows rewritten in place (a v9/v10 line 0, the flags line at a close) drop the chain and its
  checkpoints; the next save hashes from row 0 once.
- Cold `SV_RecRewind`: a save with the key must have exactly `reclines` rows and reproduce the chain; a
  malformed or repeated key refuses. The refusal is the existing failed-rewind path (a running run is voided:
  "the save's recording could not be restored"). Warm rewinds read memory and do not consult the file.
- Every load, retry restore and Multi-Session resume hashes the file: data/saves and data/resume are shared
  by the 12 lobby processes, so a seal this process wrote proves nothing about the file there now. A retry
  also records the seal it wrote in `gamestate` (outlives map_restart, not the process) and its restore
  refuses any other ("not the save this server wrote"); the seconds its hash takes are taken off P1692's
  time away ("retry: seal check N s, not charged").
- Multi-Session: ms.txt carries the same key. Buffered: the cold path above (a failed attach now says "the
  recording could not be restored -- the run continues unrecorded"; it was silent). Streamed: the park writes
  the running chain (no readback); the resume's copy chains each row (2000 a packet) and must end at the count
  with the same chain.
- A shared save (P1567 gift) checks the sender's seal before its runid row changes, then seals the new rows;
  its scan reads `recdigest` as the state reader does (tokenized, up to the first blank row).
- Saves and slots without the key (older builds, unconfirmed, streamed lobby saves, rewind-ring saves) keep
  exactly the old behaviour.

## Verified

Round 3/4: subject qwprogs 574bd58e (round 3; round 4, e8c58a71, re-ran L/R/W/H/X/O plus the new arm) against the control built from a separate worktree at a40db151
(qwprogs 2781e89d); csprogs/menu byte-identical, 0 warnings in all three VMs, qcframes clean. 25 sessions per
build plus the rewind arm, each a headless listen game on bhop_eazy (private sway, software GL), the client
pinned to one copied binary (sha a84f78e2, 0.1.73) for both builds, the build's progs copied in and hashed per
session; graded on the game's own lines. Driver, cfgs and logs: FTESurf-private/worktrees/acland-20261128-62/
fix1875-rig (drive.py, gen.py, grade.py, out/; earlier rounds in out/round1, out/round2).

| arm | subject | control |
|---|---|---|
| splice: save 1's run.rec replaced by a later attempt's first rows (same count); cold load | `does not match its save's recdigest`, "run cancelled" | "save 1 -- run resumed", recording 1 |
| save 1, save 2, warm load of save 1, save 3; cold loads of save 3 and save 2 in a new process | both resumed, recording 1 | same |
| a 6,000-row run, rewind "go" to 44 s (a keyless rewind save, warm), then a save; cold load of that save in a new process | `chain restored from row 4096 (1522 rows hashed)`, no `save has no running chain`; resumed | resumed |
| honest retry; retry slot's state.txt an empty / non-empty directory | `retry: seal check 0.001 s, not charged`, "run restored" (all three) | restored; both directories "not confirmed on disk" |
| park on a map reload, resume in the same process, buffered / streamed | resumed, recording 1 (the file hashed) | same |
| the same with the slot's run.rec replaced (same count, one row edited) between park and resume | recdigest line, "continues unrecorded" (both) | both resumed, recording 1 |
| park by quit, resume in a new process: buffered honest / +1 / -1 / edited row | honest recorded; the rest unrecorded | all four recorded |
| the same, streamed | honest recorded; +1 / edited unrecorded; -1 unrecorded (existing EOF check) | -1 unrecorded, the rest recorded |
| save 2's state.txt left at state.old | `state.txt recovered from ...state.old`, "save 2 -- run resumed" | save 2 not listed (`sl_goto 2` loads save 1) |
| (round 4) save 2 with state.txt and a stale state.old; list, load save 2, delete it; list again in a new process | `superseded ... removed`, save 2 loads; after the delete save002 holds no state file and stays unlisted | loads save 2 and deletes it; the state.old stays on disk |

Cost. QC on this PC (100k rows of 98 bytes, other sessions' rigs running): hashing a file ~1.35 us a row; the
zoned running chain ~1.5 us per recorded row. Python hashlib proxies, same chain over 98-byte rows: 0.9 us a
row here, 1.20 us on the NanoPi; 3,300 rows a second (32 players) with a string made and dropped per row:
4.7 ms a second here, 4.3 ms on the Pi (0.4-0.5% of a core). The Pi's OpenSSL has SHA-256 instructions and
FTE's C SHA-256 and QC VM do not, so its QC cost will be higher than these proxies. One-off file hashes that
remain: every load, retry restore and resume (one frame for a buffered file, estimated ~0.25 s here at 187k rows,
~1.35 s at the 1M-row cap; a streamed copy at 2000 rows a packet, ~2.7 ms each here; a retry's is not charged as
time away), a shared save, and a warm cut with no key (under 4096 rows, ~5.5 ms here). Saves and parks record
the running chain.

## Limits

- Integrity, not authentication: state.txt and ms.txt are plain text; anyone who can edit them can recompute
  the chain. On a lobby players cannot reach the files; locally the owner can.
- A Multi-Session resume checks run.rec against the claimed ms.txt, but applies the slot's state.txt as before:
  a state rewritten by another lobby between park and resume is not caught here (its recording is refused).
- After a warm cut of a stream (a lobby save-load) the stream's chain stays unknown (no rows in memory). Such a
  run is segmented and cannot park; if a retry later buffers it, that save hashes from the last checkpoint at or
  below the cut, once, before the retry's time away starts.
- Lobby streamed saves (SV_RecSnapshot, P1752 spines) and rewind-ring saves (sv_rewindstate.qc) are not sealed.
- A cold buffered load still hashes in one frame (above); nothing bounds it.
- run.rec itself is still written in place before the state: a crash between them leaves the old state with a
  new prefix, which the seal refuses cold (warm memory still works). Old keyless slots stay unbound.
- No fsync: "durable" means renamed whole, not flushed to the medium.
- Mixed builds: a pre-P1875 build copies a sealed save's `recdigest` unchanged into a shared save while it
  rewrites the runid row, so this build would cancel that save cold. Only inside a mixed-build window; lobbies
  swap together.
