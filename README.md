<p align="center"><img src=".github/title.png" alt="World of Surf" width="600"></p>

Surf and bhop with Counter-Strike: Source and [Momentum Mod](https://momentum-mod.org/)
movement, on a fork of the [FTEQW](https://www.fteqw.org/) engine. Maps and textures
are read from your own Steam games; none are included.

## Play

Download it from [proto.bar/worldofsurf](https://proto.bar/worldofsurf/) (Windows,
and Linux as a beta). You need Momentum Mod and Counter-Strike: Source installed
through Steam.

For help practising a hard gap, choose **Compare** on a recording and turn on
[Surf Adviser](tools/SURF-ADVISER.md) in the Comparison HUD settings.
After a failed run press **H**: the
[Surf Analyser](tools/SURF-ADVISER.md#surf-analyser-every-fail-part-by-part)
shows it part by part, on the ramp, next to a good run.

## Build

Linux:

```sh
git clone https://github.com/ProtoAus/WorldofSurf.git
cd WorldofSurf
./build.sh deps    # lists what to install
./build.sh         # engine, game code and map data
./ftesurf.sh       # play
```

After editing `src/`, `./build.sh qc` rebuilds just the game code. `./build.sh --help`
lists the rest.

Windows: build the engine fork, [ProtoAus/ftequakers](https://github.com/ProtoAus/ftequakers)
at the commit in [ENGINE.txt](ENGINE.txt), with MSYS2:

```sh
make -C engine m-rel FTE_TARGET=win64
make -C engine qcc-rel FTE_TARGET=win64
make -C plugins/hl2
make -C engine plugins-rel FTE_TARGET=win64 NATIVE_PLUGINS="hl2 ui_imgui"
```

Copy `engine/release/fteqw64.exe` here as `ftesurf64.exe`, with `fteplug_hl2_x64.dll`
and `fteplug_ui_imgui_x64.dll`. Then run `src\build.ps1` in PowerShell 7 and start
`ftesurf.bat`. Zone files and map lists come from the release download: copy in the
`ftesurf/` files your checkout is missing.

Stock FTEQW can't run World of Surf.

## Licence

GPLv2 or later: see [LICENSE](LICENSE). Files with their own licence beside them keep
it, such as the fonts in `ftesurf/gfx/fonts` (SIL OFL 1.1). The wireframes of map models
in `ftesurf/gfx/loadwire` are used with permission and are not under the GPL.

Valve's games and Momentum Mod are not included; World of Surf reads them from your own
Steam installs.

Engine: FTEQW by Spike and the FTE team.
