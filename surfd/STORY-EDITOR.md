# Story and Event catalogue editor

## Group times

In a map draft, press **Fill nofail + groups** (in game) or **Fill from groups**
(on the admin page). The default is Bronze `nofail`, Silver **G6**, Gold **G4**.
Select Silver or Gold to choose another group, then press Fill again. Gold must
have a lower group number than Silver. Platinum and chapter unlocks are untouched.

This looks up the selected track's full Clean leaderboard, using the larger of
Momentum and KSF, just like the game. A stage, a different bonus or a different
style is never substituted. Group limits include ties; Story requires a time
strictly below the rule. For example, a G4 of `0:42.407` becomes `time 0:42.408`.
Small groups can have identical times. Check the preview before publishing.
If no groups are available, keep the manual rules. Choosing another map or bonus
undoes generated fields that have not been edited by hand. Filling is a snapshot,
not a subscription: later leaderboard changes cannot silently move a published goal.

## Admin website

Sign in to the existing **admin** panel. From Fleet or Maps choose **Edit Story
& Events** (`/admin/story`). Choose the ladder and chapter, then a specific slot
or **Add map**. The browser suggests names from the map manifest; an exact map
name also works. Existing map and track identities cannot be replaced. Use the
Unlock and Bulk rules tabs separately. Review the before/after values and confirm
**Publish changes**. This writes the same live file as the game, not a separate
web copy. A concurrent edit causes a revision conflict: note the draft, discard,
reload and reconcile. The public leaderboard's player picker does not confer
access. There is no new password, role or public editing API.

## In game

Players can search by map name in either ladder; search preserves chapter order,
original slot numbers and normal unlock restrictions. Each tab remembers its own
query for the session.

From the disconnected main menu, a linked Steam account with the **Developer**
badge can select **Edit catalogue** on Story or Events once the service enables
it. The editor opens on the selected level. Use **Chapters** to jump directly
or the arrows to step through chapters. **Add map** fills the first reservation
in this chapter, then appends if none is free. Pick a specific empty row to fill
it instead, or **Append new slot** to keep all reservations. Appending can
renumber later chapters' levels.

Search the Maps library by part of the name, e.g. `haze`. Check the thumbnail,
tier and layout before choosing. This does not upload a BSP, zones or artwork;
the server must already know the map. New courses start with Bronze for `finish`.
Use `0` for main or a bonus number. Published courses keep their map and track.
**Unlist** hides a map without destroying its slot or rules; **Relist** restores
it. A duplicate track in this chapter points back to its existing slot.

The editor shows reserved map slots, listed and unlisted maps, and how many
listed maps still lack an active rule for each medal. Where a tier title spans
multiple chapters, it also shows the total reserved slots for that tier. These
are counts against the authored slots, not new target quotas.

- **Unlock** changes only this chapter's trophy threshold. The first chapter is
  always open. **Automatic** (blank) uses the ladder percentage of earlier
  available trophies, rounded up. A manual zero is not automatic. The item shown
  is a preview of the existing reward schedule, not a way to assign inventory.
  A spray can asks for a medal on every listed level its chapter offers (P2647),
  so adding a map raises the bar for players who do not have the can yet; an
  earned can is kept. Beta House comes when its chapter opens.
- **Bulk rules** changes one medal on every listed map of this chapter, leaving
  hidden maps and the unlock alone. Blank clears the medal; `soon` reserves it
  without awarding it. **Map** edits just the selected course.
- **Review** shows the proposed change. Only **Publish changes** sends it.
  **Back** returns to the draft. **Discard** restores the last loaded values.
  On a revision conflict, note your draft, discard, reload and reconcile it.

See [`story.txt`](story.txt) for supported challenge syntax, e.g.
`finish`, `time 1:20.500`, `stage 3 0:15.250`, `nofail` or `rank 10`. Platinum
is worth four trophies; nothing grants platinum until a live rule is authored.
Medals and derived unlocks are recalculated from eligible runs, so changing a
rule, adding platinum, or unlisting a map can change existing progress.

## Rollout and rollback

- Ship the matching service, `admin.py`, admin templates (including `admin_story.html`)
  and `story_editor.py` together. The admin web editor uses session, same-origin
  and CSRF checks; both editing paths require `SURFD_STORY_EDITOR=1`.
- Roll out the nginx `/api/social/menu`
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
