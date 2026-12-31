# P2429 — Story and Events progress

## Verification

From the checkout root, run `python -B surfd/test_story.py`, `python -B surfd/test_web.py`, `node tools/test_web_frontend.js` and `python -B tools/sitenav.py --check`. The new API controls use a temporary database; no handles, sessions, or live runs are needed. They cover public identity, unavailable data, distinct finish and medal states, unlisted slots and challenge details. The JS controls exercise duplicate names, the remembered pick, stale and malformed responses, blocked storage, the track link and the return path. The native editor has a separate read-only smoke cfg: `exec cfg/test/p2429progress.cfg`.

## Release checks

Deploy the backend and matching board files together. Do not publish the tabs as a static-only release. On **both** `/ftesurf/board/` and `/worldofsurf/board/`:

1. Check `api/story?list=story` and `api/story?list=events` under that prefix, HTTP 200 and `Cache-Control: no-store`. A guest sees public standings and chapter goals, no personal marks. An unknown handle must never render an empty personal scorecard. A cold or stale result can be marked pending; refresh to check the updated result.
2. Open `#ladder=story`, choose a public WOS player by name and use **View as**. Compare their trophies, highest medals, next unlock and a known main or bonus against the game. A stage achievement need not be a finish. Unfinished excludes reserved, untimed and inactive courses. **No medal** also excludes courses without live goals.
3. Choose another player from **Trophy leaders**. Check that **My pick** returns to the saved profile. Open a bonus, verify its number, and go back to the same ladder. In Maps, check course ticks against a known finish. Reload, then **Clear** and reload. No sign-in should be required or simulated.
4. Repeat at phone width. Check the player search, standings disclosure, jump to chapter and scrolling. A missing screenshot must leave a usable board link. No browser permissions, account mutation, or administrative actions are part of this test.
