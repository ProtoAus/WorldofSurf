# Import local GoldSrc maps (Linux)

Open **Maps → Library → GoldSrc → Import local maps**. The button works offline and refreshes the finder when the scan finishes. Use the original map name to search, or switch the GoldSrc filter to **Installed**. Local rows use **Play**, not the lobby or download flow.

Place each extracted map in a subfolder of `ftesurf/downloads/goldsrc/`, with its assets beside it or in the usual `maps/`, `models/`, `sound/`, `sprites/`, `gfx/env/`, and `gfx/detail/` layout. A map's own `maps/<map>_detail.txt` brings its detail textures (the `gfx/detail/` images it names that you supply). Put ZIP/RAR archives (including archives with wrapper directories) under `ftesurf/downloads/goldsrc/zipfiles/`. You can leave an archive and its extracted copy in place. The scanner deduplicates the same BSP, prefers the more complete asset set, and gives different BSPs separate internal IDs even when they share a name.

Generated `.pk3` files and `catalog.txt` live under `ftesurf/downloads/goldsrc/imported/`. Neither the sources nor official packages are modified. When you play an imported map, the engine mounts only that package and the needed installed Steam content; switching maps retires the package. Missing-asset warnings mean neither the supplied files nor the available stock content satisfied all references. Add any missing custom assets next to the BSP and scan again. Archives cannot supply configs, game code, or executables.

## Linux dependencies and development

Linux requires `/usr/bin/python3`, plus `libarchive` for RAR and `/usr/bin/unrar` for some legacy RAR compression filters. For an isolated install, `-goldsrcimportinput /absolute/path/to/goldsrc` scans the separate source directory without writing into it. The importer does not need Steam to package maps, but some maps reference assets that are not redistributed with the package. To inspect per-source diagnostics, start the game from a terminal or run the importer directly:

```sh
python3 -I ftesurf/scripts/goldsrc/gsrcimport.py "$PWD/ftesurf/downloads/goldsrc" \
    --stock-valve "/path/to/Half-Life/valve" \
    --stock-cstrike "/path/to/Half-Life/cstrike"
```

All stock arguments are optional (including `--stock-czero`). `python3 -I tools/test_gsrcimport.py` tests synthetic folder, ZIP, and RAR import without an install or Steam assets. Do not publish imported packages or proprietary assets.

Both Python helpers in `ftesurf/scripts/goldsrc/` are included in the standard signed update. If either source changes, update its SHA-256 in `engine/common/fs.c`'s `GSIMPORT_MAIN` / `GSIMPORT_PACK` pins in the engine fork, then rebuild the native client. The Linux release checks the staged helper bytes against the actual binary; the engine checks those bytes again before running them. `tools/gsrcpack.py` remains the official packer CLI.
