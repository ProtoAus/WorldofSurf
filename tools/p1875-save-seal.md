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
- `recdigest <sha256 hex>`: a chain over the prefix rows, seed `SHA256("FTESURF-RECDIGEST 1")`, then
  `H = SHA256(H "\n" row)` per row. SV_RecPut extends it as each row is written, buffered or streamed
  (`rec_dg`, keyed to the recording's serial and warm-rewind generation). A save records the running value
  beside `recprefixok 1` (P969's row compare proves the file equals memory); a warm rewind takes the save's
  key as the chain at its mark. Rows rewritten in place (a v9/v10 line 0, the flags line at a close) drop it,
  and the next save rehashes once.
- Cold `SV_RecRewind`: a save with the key must have exactly `reclines` rows and reproduce the chain; a
  malformed or repeated key refuses. The refusal is the existing failed-rewind path (a running run is voided:
  "the save's recording could not be restored"). Warm rewinds read memory and do not consult the file.
- A retry and a Multi-Session park record the seal they wrote in `gamestate` (outlives map changes, not the
  process). The restore/resume in the same process compares the key with it instead of rehashing the file;
  a resume in another process, or after a restart, hashes it. A retry's restore therefore adds nothing to
  P1692's time away.
- Multi-Session: ms.txt carries the same key. Buffered: the cold path above (a failed attach now says "the
  recording could not be restored -- the run continues unrecorded"; it was silent). Streamed: the park writes
  the running chain (no readback); the resume's copy chains each row (2000 a packet) and must end at the count
  with the same chain, unless this process holds that seal.
- A shared save (P1567 gift) checks the sender's seal before its runid row changes, then seals the new rows;
  its scan reads `recdigest` as the state reader does (tokenized, up to the first blank row).
- Saves and slots without the key (older builds, unconfirmed, streamed lobby saves, rewind-ring saves) keep
  exactly the old behaviour.

## Verified

Round 2 (this commit): subject qwprogs 92682ee1 against the control built from a separate worktree at a40db151
(qwprogs 2781e89d); csprogs/menu byte-identical, 0 warnings in all three VMs, qcframes clean. 19 sessions per
build, each a headless listen game on bhop_eazy (private sway, software GL) with the build's progs copied in and
hashed; graded on the game's own lines. Driver, cfgs and logs: FTESurf-private/worktrees/acland-20261128-62/
fix1875-rig (drive.py, gen.py, grade.py, out/; round 1's logs in out/round1).

| arm | subject | control |
|---|---|---|
| splice: save 1's run.rec replaced by the first rows of a later attempt's save, same count, state untouched; cold load in a new process | `does not match its save's recdigest`, "run cancelled", recording 0 | "save 1 -- run resumed", recording 1 |
| honest cold load of save 2 (sealed from the running chain) | resumed, recording 1 | same |
| save 1, save 2, warm load of save 1, save 3; then cold loads of save 3 and save 2 in a new process | both resumed, recording 1 | same |
| honest retry | `seal held by this process; not rehashed`, "run restored" | "run restored" |
| retry slot's state.txt an empty / non-empty directory | moved aside, held seal, "run restored" | "save point not confirmed on disk" |
| park on a map reload and resume in the same process, buffered and streamed | `seal held ... not rehashed`, resumed, recording 1 | resumed, recording 1 |
| park by quit, resume in a new process, buffered: honest / +1 row / -1 row / one row edited | honest recorded; the other three "continues unrecorded" (count or recdigest line) | all four recorded |
| the same, streamed (the park wrote the running chain, no readback) | honest recorded (the copy rehashed and matched); +1 / edited: recdigest line, unrecorded; -1: unrecorded (existing EOF check) | honest, +1, edited recorded; -1 unrecorded |

No subject session printed `save rehashed` (the dev line when a save has no running chain): every save and park
above recorded the running value, and the cold loads/resumes that rehashed those files matched it.

Cost. QC on this PC (100k rows of 98 bytes, three repetitions, other sessions' rigs running): the chain over a file
0.132-0.138 s (~1.35 us a row); the zoned running chain 0.145-0.156 s per 100k rows (~1.5 us per recorded row,
~0.16 ms a second per player at ~104 rows/s). Python hashlib proxy, same chain over 98-byte rows: this PC
0.88-0.93 us a row, the NanoPi 1.20-1.21 us (0.23 s for 187k rows), read-only and niced. The Pi's OpenSSL has
SHA-256 instructions and FTE's C SHA-256 and QC VM do not, so the Pi's QC figure will be higher than 1.35 x 1.3.
What still hashes a file, all one-off: a cold load or resume in another process or after a restart (one frame for
a buffered file, estimated from the per-row cost: ~0.25 s here at 187k rows, ~1.35 s at the 1M-row cap; a streamed copy spreads it at 2000 rows a
packet, ~2.7 ms each here), a save after a rewrite or a keyless load (once), a shared save (sender's check and the
reseal). Saves, parks, retries and same-process resumes no longer hash. MS_DIGESTMAX is gone: no park reads back.

Round 1 (dd985b76) measured the same splice/retry/park arms with a per-save hash; its logs are in out/round1.

## Limits

- Integrity, not authentication: state.txt and ms.txt are plain text; anyone who can edit them can recompute
  the chain. On a lobby players cannot reach the files; locally the owner can.
- A held seal (retry, same-process resume) trusts that this process's own file was not changed between its
  write and the restore; only a load in another process or after a restart rereads the rows.
- Lobby streamed saves (SV_RecSnapshot, P1752 spines) and rewind-ring saves (sv_rewindstate.qc) are not sealed.
- A cold buffered load still hashes in one frame (above); nothing bounds it.
- run.rec itself is still written in place before the state: a crash between them leaves the old state with a
  new prefix, which the seal refuses cold (warm memory still works). Old keyless slots stay unbound.
- No fsync: "durable" means renamed whole, not flushed to the medium.
- Mixed builds: a pre-P1875 build copies a sealed save's `recdigest` unchanged into a shared save while it
  rewrites the runid row, so this build would cancel that save cold. Only inside a mixed-build window; lobbies
  swap together.
