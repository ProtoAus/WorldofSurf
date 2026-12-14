# Updating the public surf and bhop zone library

[Download page](https://proto.bar/worldofsurf/zones.html) · [Independent repository](https://github.com/ProtoAus/world-of-surf-zones) · [Latest 7z](https://github.com/ProtoAus/world-of-surf-zones/releases/latest/download/world-of-surf-zones.7z)

This is an operator-reviewed snapshot, **not** a job that publishes whatever arrives on a game server. The source is the complete public mirror's `ftesurf/maps/zones/local/*.json` inventory, never a player's files or level assets. The catalogue provides the displayed map tier (field 4, zero-based; 0 = unrated), mode and eligibility for conversion. Don't infer that the catalogue's zone flag guarantees a downloadable file: some timers are embedded. Keep original case in native names. No map aliases or name guessing.

## Build and check

Run from a clean, reviewed World of Surf checkout with Python 3 and `7z`. Use a fresh owned output path and an unused tag `YYYY-MM-DD` or `YYYY-MM-DD.N`. The optional cache is a previous snapshot's `native/`; each hit must match the new public size and digest. Without it, every object is downloaded.

```sh
python3 -B tools/zone_library.py "$OUT" --tag "$TAG" --cache "$PREVIOUS/native"
python3 -B tools/test_zone_library.py --snapshot "$OUT"
python3 -B tools/test_shavit_zones.py --test-root "$OUT/export-tests"
```

The generator captures and rechecks the catalogue and mirror, generates `dataset/`, `zones.html`, `world-of-surf-zones.7z` and its `.sha256`, extracts the pack and compares the full file set. It does not modify another checkout, post to GitHub or deploy. Do not publish the whole output directory. The page includes every map as ordinary links for crawlers and browsers without JavaScript. Filters and saving raw GitHub bytes under the exact filename are progressive enhancements.

Review the diff, counts, removals, source terms and new native metadata before publishing. Only public zones with permission belong here. Recheck timer versions before changing compatibility claims. The [exporter](shavit_zones.md) refuses partial maps; reshaped candidates can include larger boxes or taller triggers. Stock bhoptimer's [JSON names](https://github.com/shavitush/bhoptimer/blob/4d8e3ccbca145b1fa1cf798bc491e81e456e3f70/addons/sourcemod/scripting/shavit-zones-json.sp) and [track limit](https://github.com/shavitush/bhoptimer/blob/4d8e3ccbca145b1fa1cf798bc491e81e456e3f70/addons/sourcemod/scripting/include/shavit/core.inc) exclude checkpoints and bonuses above 8. These checks concern JSON only, never CS:S execution or ranked timing. Verify those separately on the intended map build.

## Publish in order

1. In a clean checkout of **ProtoAus/world-of-surf-zones**, update only `native/`, `z/`, `README.md`, `report.json`, `REVIEW-REQUIRED.txt` and `LICENSE-DATA.md` from `dataset/`. Resolve deletions explicitly. Verify the full staged tree byte-for-byte against the extracted archive; retain native line endings. Commit, inspect, push the exact reviewed SHA to main and an unused tag matching `$TAG`. Do not overwrite tags or upstream repositories.
2. Publish that tag's two assets with `gh release create "$TAG" "$OUT/world-of-surf-zones.7z" "$OUT/world-of-surf-zones.7z.sha256" --repo ProtoAus/world-of-surf-zones --verify-tag --latest --title "World of Surf zones · $TAG" --notes-file "$NOTES"`. Check the public repository tree, both tagged raw formats and the downloaded digest before changing the website. Never post an unsolicited upstream PR or claim endorsement.
3. Copy **only** `$OUT/zones.html` to `src/release/site/zones.html`, run `python3 -B tools/sitenav.py --check`, test search, tier/timer filters and saving both file types. Commit and publish the reviewed page via [presentation publication](../src/release/present.md), or the next normal release. The site page pins the archive and all JSON links to one tag, so old cached pages keep working. The home page also links directly to the latest pack. Verify both site paths, page hashes, protected feeds and rendered links after publication. Keep the rollback pointer. A presentation is not a game release.
