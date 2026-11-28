# P1875: a save's state appears whole, and names the rows it confirmed

Claim: tools/p1875-claim.md. QC only (server progs); no engine, pin, recording-format, client or menu change.

## Problem

P969 reads a buffered prefix back row by row and records `recprefixok`, but a cold load of a confirmed save
only checked the row count, so any other file with the same count attached (a splice from another save, or a
later edit). state.txt was rewritten in place, so a crash could leave it torn. Multi-Session cleared the P969
key: a buffered slot attached a run.rec of any length, and a streamed slot's copy checked only that the file
had at least its stated lines.

## Change

- `SV_SaveWriteState` writes `state.tmp` and renames it over state.txt after the prefix and the state readback
  (`SL_StatePlace`). The Windows dedicated server's CRT rename does not replace, so a failed first rename removes
  the old file and tries once more. An unconfirmed prefix still places its state (recprefixok 0, no seal), so
  P969's warm rewinds are unchanged.
- `recdigest <sha256 hex>`: a chain over the confirmed rows, seed `SHA256("FTESURF-RECDIGEST 1")`, then
  `H = SHA256(H "\n" row)` per row, built in P969's readback loop. Written only beside `recprefixok 1`.
- Cold `SV_RecRewind`: a save with the key must have exactly `reclines` rows and reproduce the chain; a
  malformed or repeated key refuses. The refusal is the existing failed-rewind path (a running run is voided:
  "the save's recording could not be restored"). Warm rewinds read memory and do not consult it.
- Multi-Session: ms.txt carries the same key. Buffered: from the park's prefix write; the resume checks it
  through the same cold path, and a failed attach now says "the recording could not be restored -- the run
  continues unrecorded" (it was silent). Streamed: the park reads the renamed slot back once (at most
  MS_DIGESTMAX, 4 MiB); the resume's copy chains each row and must end at the count with the same chain.
- A shared save (P1567 gift) checks the sender's seal before its runid row changes, then seals the new rows.
- Saves and slots without the key (older builds, unconfirmed, streamed lobby saves, rewind-ring saves, streams
  over the cap) keep exactly the old behaviour.

## Verified

Subject qwprogs a66ed1d0 (this commit's tree) against a control built from a separate worktree at a40db151
(qwprogs 2781e89d); csprogs/menu byte-identical, 0 warnings in all three VMs, qcframes clean. Each session is
a headless listen game on bhop_eazy (private sway, software GL), the build's progs copied in and hashed per
session; graded on the game's own lines. Driver, cfgs and logs: FTESurf-private/worktrees/acland-20261128-62/
fix1875-rig (drive.py, gen.py, out/).

| arm | subject | control |
|---|---|---|
| splice: save 1's run.rec replaced by the first 468 (ctl 459) rows of a later attempt's save, state untouched | `does not match its save's recdigest`, "run cancelled (the save's recording could not be restored)", idle, recording 0 | "save 1 -- run resumed", running, recording 1 |
| honest cold load (save 2, same session) | run resumed, recording 1 | same |
| honest retry | "run restored at 0:02.595" | "run restored at 0:02.610" |
| retry slot's state.txt an empty directory (exercises the fallback) | run restored | "save point not confirmed on disk" |
| ... a non-empty directory | `state.txt was not placed`, not confirmed; no state.tmp left | not confirmed |
| buffered park/resume, honest | "run resumed ... session 2", recording 1 | same |
| ... slot run.rec +1 row / -1 row / one row edited | count or recdigest line, "continues unrecorded", "(unrecorded)" | all three resumed, recording 1 |
| streamed park/resume, honest | "restoring the recording", resumed, recording 1 | same |
| ... +1 row / edited | recdigest line, unrecorded | both resumed, recording 1 |
| ... -1 row | unrecorded (the existing early-EOF refusal) | same |

The interrupted rename is covered by construction plus the splice arm: run.rec lands before the state, so an
interruption leaves either no state.txt (a new slot is not listed) or the old state beside a new prefix, which
is the splice arm's pair. The gift path is compiled, not driven by an arm (it needs two players).

Cost (this PC, peers' rigs running, 100k synthetic 62-byte rows, three repetitions): P969's readback compare loop
0.019-0.028 s, with the chain 0.148-0.157 s; the chain alone (a cold load's check) 0.121-0.129 s, about 1.25 us a
row. Real rows average ~98 bytes, one more SHA-256 block each, so expect more. A save of a 100k-row buffered
prefix goes from ~0.05 s to ~0.18 s; lobby saves stream and do not pay it. The stream park's fgets loop was not
measured separately (the bench's fgets arm read nothing).

## Limits

- Integrity, not authentication: state.txt and ms.txt are plain text; anyone who can edit them can recompute
  the chain. On a lobby players cannot reach the files; locally the owner can.
- Lobby streamed saves (SV_RecSnapshot, P1752 spines) and rewind-ring saves (sv_rewindstate.qc) are not sealed.
- A streamed Multi-Session slot over 4 MiB (roughly 40k rows) is count-only, as before; the park's readback is
  one frame (about 0.05 s here at the cap, estimated from the chain's per-row cost above).
- run.rec itself is still written in place before the state: a crash between them leaves the old state with a
  new prefix, which the seal refuses cold (warm memory still works). Old keyless slots stay unbound.
- No fsync: "durable" means renamed whole, not flushed to the medium.
