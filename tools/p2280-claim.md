# P2280 claim

Owner: Claude Code session (worldofsurf, tick input / cl), claimed 2026-12-12 (see file mtime) UTC.
Task (Lex): make P2275's per-tick input checkable by the anti-cheat so lobbies can set fs_tickinput2 1 and the fps
floor drops to 10 everywhere. Engine records each frame's time on the tick clock; reccheck gains a fill-in rule that
recomputes every aimed command from the two drawn frames; the server's .rec declares whether tick input was allowed.
Root: FTESurf-worktrees/tickcheck-20261212-cl (engine/ + wos/ worktrees).
Files: engine client/cl_input.c (+ whichever file writes the timing record), server recorder; WOS tools/reccheck.py
(+ hidcheck.py if the record goes in the journal), src/client view writer if needed, ENGINE.txt, PATCHNOTES.md.
Landed 2026-12-12T16:27Z UTC on main: engine 1dd173571 (tag patch-2280) + this WOS commit, after 31 review rounds. Not released: rides the update after 0.1.91 (surfd generation, lobby qwprogs, client); lobbies set serverinfo fs_tickinput2 1 only after the readers are live.
