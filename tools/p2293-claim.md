# P2293 claim: Christmas mode tuning (worldofsurf-77)

Lex, 12 Dec 2026 after 0.1.91: snow density/size/alpha, PVS for falling snow (colinblaster_69000 shows every stage's snow
through the sky), deep-snow patches (the "ice square" look, lightmap from below, reach the walls), streaks at speed,
foot drags, prop lighting from the ground and a gap from walls, tensor2/utopia performance, cvars to tune it all.
Root: FTESurf-worktrees/xmastune-20261212-77. Files: cl_snow.qc, cl_xmas.qc, cl_winter.qc, cl_hudedit.qc,
ftesurf/glsl/ftesurf_snow*.glsl, ftesurf/scripts/winter.shader, maybe engine r_snowcover (defaultwall.glsl).

13 Dec: engine half PUSHED (ftequakers 3a28f90df, tag patch-2293: getlight(org, 1) reads the floor's lightmap,
FTESURF_GETLIGHT_LIGHTMAP). WOS half: cl_snow.qc, cl_xmas.qc, cl_winter.qc, cl_defs.qc, glsl ftesurf_snow2 /
ftesurf_snowpatch2 / ftesurf_snowcover_v4, scripts/winter.shader, colinblaster -lit2 meshes + gfx/winter chunk list
(tools/winter_chunks.py), snowpatch2.iqm (tools/snowpatch.py). Rides the next client release with lobby csprogs.
