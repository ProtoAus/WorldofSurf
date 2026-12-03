# Story and Event catalogue editor

Players can search by map name in either ladder; search preserves chapter order,
original slot numbers and normal unlock restrictions. Each tab remembers its own
query for the session.

From the disconnected main menu, a linked Steam account with the **Developer**
badge can select **Edit catalogue** on Story or Events once the service enables
it. Use Previous/Next to choose the chapter by its title and trophy unlock. Pick
an existing map, fill a reserved slot, or use **Append new map**. Adding a map
uses the server's existing map library, not a BSP or zone upload. Main track is
bonus `0`; published courses keep their map/track identity. **Unlist** hides a
map without destroying its slot or rules; **Relist** restores it. Changes take
effect only after Publish and confirmation.

The editor shows reserved map slots, listed and unlisted maps, and how many
listed maps still lack an active rule for each medal. Where a tier title spans
multiple chapters, it also shows the total reserved slots for that tier. These
are counts against the authored slots, not new target quotas. Chapter changes
can set the trophy threshold (blank means automatic) and/or apply one medal rule
to all listed maps in the chapter. Keep **Unlock only** selected to avoid bulk
medal edits. A blank individual rule clears it; `soon` reserves it without
awarding it. See [`story.txt`](story.txt) for supported challenge syntax, e.g.
`finish`, `time 1:20.500`, `stage 3 0:15.250`, `nofail` or `rank 10`. Platinum
is worth four trophies; nothing grants platinum until a live rule is authored.
Medals and derived unlocks are recalculated from eligible runs, so changing a
rule, adding platinum, or unlisting a map can change existing progress.

## Rollout and rollback

- Roll out the service (including `story_editor.py`), the nginx `/api/social/menu`
  body limit, and matching engine/menu/server QuakeC before enabling editing or
  publishing platinum. The editor is off unless `SURFD_STORY_EDITOR=1`.
- Verify the initial live `SURFD_STORY` catalogue parses cleanly and back it up.
  The service user must be able to atomically replace it and write an adjacent
  `.lock` file. Keep the directory owner-controlled, and use the same Unix owner
  for `story_push.py` and the service. A Developer badge authorizes this editor
  only, not the website admin or unrelated game administration.
- Publishing writes the live `story.txt`; it does not edit the Git copy. When
  using `tools/story_push.py`, fetch and reconcile the live copy first and pass
  `--expected-live-sha256` for the exact predecessor reviewed. Both publishers
  take the same exclusive lock; the editor requests also require that full file
  revision. Do not manually replace the file while editing is enabled.
- Disable with `SURFD_STORY_EDITOR=0`. To roll back a catalogue change, inspect the
  current revision and republish a known-good copy using the predecessor check.
  A server downgrade needs a catalogue without any of the new directives.
