# The 3D run viewer (Patch 825)

`surfd/web/watch.html#r=<replay id>` plays a board run in the browser: the map
drawn by a WebGL 2 renderer of our own, the camera driven by the run's recording, and the run's numbers beside it. The board's run page links to it
("Watch in 3D").

## Build

    cd src/viewer
    npm ci
    npm run typecheck
    npm run build          # writes surfd/web/watch.js (committed: surfd ships it)

`node build.mjs --dev` writes an unminified bundle with an inline source map. The
build is deterministic for a given source tree and esbuild version (pinned in
package.json), and it prints the bundle's sha256.

## Where things are

Everything in `src/` is ours; besides it the bundle holds gl-matrix, fflate (inflate)
and fzstd (Zstandard), all MIT.

- The page: `main.ts`, `view.ts` (canvas, camera, frame), `rec.ts` (reads FTESURF-REC),
  `playback.ts` (interpolates it as `tools/watchtrace.py`, cl_watch.qc's model, does),
  `zones.ts` (the map's zone file, and stage times from it), `world.ts` (zones, the run
  line and the bodies in the 3D view), `settings.ts`, `energy.ts`, `store.ts`,
  `handles.ts` (below), `stream.ts` and `preview.ts` (a map still downloading).
- `files.ts` finds a map's files: its pakfile, then the visitor's games (VPKs and loose
  files), then what was kept. `missing.ts` stands in for textures nobody provided.
- `archive/`: zip, VPK and LZMA. `unpacker.ts` runs the unpacking in up to four workers.
  They are the same bundle again (`entry.ts` tells page from worker), because the page's
  CSP allows no blob: script.
- `bsp/`: the map file. `bsp.ts` reads the lumps (versions 19 to 21 and Strata's 25),
  `visibility.ts` the tree and what is seen from where, `lightmap.ts` packs the light,
  `world.ts` builds the triangles, `decals.ts` cuts overlays and decals onto them.
  Maps converted from other games carry the texture and light coordinates of their
  points in the game lump `pmti`; without it their shadows land in the wrong places.
- `material/`: VMT scripts, VTF pictures, and what of them the shaders understand.
- `model/`: MDL, VVD and VTX files, the light on props, and drawing them instanced.
- `render/`: the WebGL context, shaders, camera, fog, automatic exposure, colour correction,
  the frame of a map (`scene.ts`) and the order it is loaded in (`load.ts`). The judge for
  how bright and which colour is the game, not another viewer. Like the game it puts light on
  the screen with a plain 2.2 power, not sRGB's curve; dark places come out brighter.

A map is untrusted input: every count and offset is checked against the file before
anything is allocated for it, the tree is walked with a step limit, and a part that does
not read (props, overlays, one texture) is left out while the rest is shown. Only a map
without readable geometry is refused, with the reason on the page.

What is not drawn: particles, sprites, ropes, detail props (grass), doors in any place but
their first. Water and refracting glass show their colour and a mirrored cube map, not
the scene behind them bent.

## What the server sends

`/board/api/run/<rid>/track` (surfd `web_run_track`, `recplot.track`) is a filtered
FTESURF-REC: the run page's header allowlist plus `eye`, 11 sample columns, the
timer/snap/ride records. Same gate as `/board/api/run/<rid>`. `src/rec.ts` reads it
and a whole .rec from disk alike.

## Maps and textures

The run header and filtered track start together before WebGL setup. Either can
start the BSP; only the track is needed for playback. The overhead route works
without the map, WebGL or header. A known-length BSP whose last lump is an
uncompressed pak can show a lit, patterned world as soon as its other lumps
arrive. No second transfer: `stream.ts` fills one buffer, then the viewer attaches
the ZIP to the already parsed BSP. Non-tail layouts use a complete file. Large
compressed archives can still use a preview during decompression, even locally.
The detailed scene replaces the preview after world materials bind without
resetting the playhead or camera. Missing or late props do not block playback.
A known cached BSP gets a HEAD check (length and modification time) instead of
opening another full GET. Retrying a changed or evicted map still downloads it.

The download URL is `https://play.proto.bar/maps/<map>.bsp` and may redirect to
`maps.proto.bar` or the exact configured R2 endpoint. CORS is required at every
hop; both watch HTML paths carry the viewer-only `connect-src` allowance. Keep
it in sync with `WEB_CSP_WATCH` in surfd.

Visitors can explicitly use a matching local BSP or choose a WOS install, gamedir
or maps folder. This overrides the download for that map. Optional Steam content
is separate: choose the game or its Steam library (Chrome's directory picker
remembers its last location; Firefox and blocked Chromium pickers use a folder
input). The page cannot automatically resolve local paths or ask the browser to
open a particular Steam directory. The Windows, Linux and Flatpak paths are hints.

The BSP's packed materials win, followed by selected or previously kept game
content. Otherwise the tile generator uses a selected WOS `scripts/matcolours.txt`,
the same-origin WOS index, BSP reflectivity, then a deterministic colour. The
seven WOS relief patterns supply the diffuse detail; normal and detail inputs
fall back to neutral samples. Strata VTF 7.6 textures in Momentum's packs are
decoded locally (including Zstd AXC mips, via fzstd); cached copies stay
compressed. No Valve pixels are hosted or reconstructed.

**Map content** reports missing or unreadable files, not failed requests for
optional variants. Map dependencies are hints for additional packs, not a
requirement for playback. The normal boot packs have separate compact filename
fingerprints; loose directory matches are only suggestions. CS:GO means the
Legacy Source 1 install, not CS2. Momentum's `mount` supplies HL2 and Episodes.
No folder contents or asset names go back to the site.

Refresh `../release/site/viewer-index.json` from a complete WOS install and the
local Steam directories (Python with Pillow). It is a separate, optional site
asset, not part of the JS bundle; a missing index does not block playback.
From `src/viewer`:

    python -B tools/viewer_index.py /path/to/ftesurf /path/to/steamapps/common

To check a slow map in DevTools, disable Keep downloaded maps and throttle the
BSP response. `watchState().mapSource` should progress from `geometry` to
`download` on a large map such as surf_artois. Restore the setting, reload twice
and check the final `kept` load has a HEAD but no map GET. Use the same replay
time for both views. Test each browser with no folders and then with a game.

## Zones and stage times (Patch 829)

The zone file is the one the game downloads,
`https://play.proto.bar/ftesurf/maps/zones/local/<map>.json`; a map without one
draws no zones and infers nothing. A run whose recording has no `split` records
(every import) gets its stage times from the first touch of each stage zone in
order, shown with ≈; the touch test is the game's (`Zone_BoxInside`), because
one region in ten is concave. `tools/zones_check.ts` compares that inference with
the recorded splits: 52 of 52 within 0.05 s on 19 Oct, splits at a restart not
compared. The surf_666 AnnA/p426 harness fixtures were made on another zone set
and are left out.

Zones, line and bodies are drawn after the map with its depth (`render/marks.ts`); what is
behind the map is drawn at 15%.

## Display settings, energy, what is kept (Patch 834)

`settings.ts` binds every `data-set="<key>"` control in watch.html (the Display panel
inside the stage, so it works in full screen, and the storage controls in the files card)
and remembers them in localStorage. The clean view (H) hides the HUD, labels, run line
and zones and keeps the bodies. Energy (`energy.ts`) is the game's `Strafe_Energy`,
z + |v|²/2g, from `hud_energy_ref`'s two zeros: the ground under the last jump (default;
before the first jump it follows the ground) or the start zone's floor; gravity 800 unless a
local .rec's `pmpin` says otherwise. A recording with no ground flags (some imports) can
only use the start.

`store.ts` keeps, in Cache Storage: downloaded maps (one version per map, matched to the
download's Content-Length and Last-Modified; both are readable after the redirect) and every
file a map read from the visitor's games (`MapFiles`: pakfile, then the games, then
what was kept). Each store is trimmed least-recently-used to its budget. `handles.ts`
remembers folders picked with showDirectoryPicker (never under Program Files, which Chrome
refuses). Measured 19 Oct on the PC: picking Counter-Strike Source lists 21,845 files in
5.1 s; all of `common`, 300,487 files in 96 s, of which `files.ts`'s KEEP filter keeps
8,700.

## Frame time

Frames a second with the rate uncapped (31 Dec 2026, Chromium, 1280x800, a desktop card),
the third-party renderer used until then against this one, at three places on each map:

| map | before | now | triangles now |
|---|---|---|---|
| surf_boreas | 1505, 171, 185 | 2260, 795, 797 | up to 1,145,000 |
| surf_demise | 105, 347, 110 | 578, 1894, 495 | up to 1,101,000 |
| surf_fantasy_css | 167, 178, 298 | 664, 685, 990 | up to 549,000 |
| surf_fairy | 180, 88, 177 | 766, 505, 1212 | up to 391,000 |
| surf_starlight | 430, 168, 393 | 1361, 614, 1148 | up to 309,000 |
| bhop_canals | 122, 73, 167 | 1343, 1176, 1444 | 5,000 |

What is drawn is chosen by the map's visibility and the view, in cells of the world and
prop by prop; `watchState().drawn` says how much. `tools/fps.mjs` measures it.

## Checks

    npx esbuild tools/watch_content_check.ts --bundle --platform=node --format=esm --outfile=<tmp>/watch_content_check.mjs
    node <tmp>/watch_content_check.mjs    # Node 20+, no Steam files required
    python tools/lzma_ref.py MAP.bsp > ref.txt
    npx esbuild tools/lzma_check.ts --bundle --platform=node --outfile=<tmp>/c.cjs
    node <tmp>/c.cjs MAP.bsp ref.txt            # TS LZMA against Python's

    npx esbuild tools/zones_check.ts --bundle --platform=node --outfile=<tmp>/z.cjs
    node <tmp>/z.cjs RUN.rec ZONES.json [RUN.rec ZONES.json ...]

    npx esbuild tools/bspcensus.ts --bundle --platform=node --format=esm --outfile=<tmp>/b.mjs
    node <tmp>/b.mjs <dir of .bsp> out.jsonl [max MB]    # every map through the reader, no browser

    python tools/serve.py --maps <dir of .bsp> --rec ID=run.rec --info ID=run.json [--zones <dir of zone .json>] [--steam <steamapps/common>]
    PUPPETEER_DIR=<dir with puppeteer-core> node tools/shot.mjs "http://127.0.0.1:8825/board/watch.html#r=ID" <out> 20,eye 20,chase

`surfd/test_web.py` section 6b2 covers the route, its gate and the page's CSP.
