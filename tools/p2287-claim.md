# P2287 claim

Owner: Claude Code session worldofsurf-77, claimed 2026-12-12T05:36Z UTC.
Task (Lex): Christmas mode rework for the next release (on by default until 8 Jan, snow on every floor + snow
footsteps, snowfall, zone props, deformable snow, Santa hat on default/Quake models, sleigh bells/ho ho ho).
Root: FTESurf-worktrees/xmas-20261212-77 (wos/, engine/).
Files: WOS src/client/cl_snow.qc, cl_winter.qc, cl_weather.qc (gates), cl_inventory.qc (Santa hat), new client
files for snow cover/props/audio, ftesurf/glsl + scripts snow shaders, default.cfg r_christmas line, PATCHNOTES,
sounds/models under ftesurf/sound/christmas + models/christmas; engine world GLSL (defaultwall, hl2 vmt
lightmapped/transition) for the floor snow blend. Quake ragdoll files only by hook calls, after P2286 lands.
