!!ver 130
!!samps roof=0 snow=1 vis=2
// P2293: ftesurf_snowcover_v3 with PVS chunks (tools/winter_chunks.py). The -lit2.iqm texcoord u is the roof mask's
// coordinate plus the polygon's chunk as a whole number; vis (256 x 1, cl_winter.qc) holds 255 in red for a chunk the
// eye's PVS reaches. A hidden chunk's triangles go past the far plane, so another stage's snow is not drawn through
// Source's sky.
#include "sys/defs.h"
varying vec2 roofuv, snowuv;
varying float height;
varying vec3 maplight;
#ifdef VERTEX_SHADER
void main()
{
	float chunk = floor(v_texcoord.x);
	roofuv = vec2(v_texcoord.x - chunk, v_texcoord.y);
	snowuv = v_position.xy * (1.0 / 128.0);
	if (abs(v_normal.z) < 0.5)
		snowuv = abs(v_normal.x) > abs(v_normal.y) ? v_position.yz * (1.0 / 128.0) : v_position.xz * (1.0 / 128.0);
	height = v_position.z;
	maplight = v_colour.rgb;
	int id = int(chunk);
	ivec2 n = textureSize(s_vis, 0);
	if (id < n.x && texelFetch(s_vis, ivec2(id, 0), 0).r < 0.5)
		gl_Position = vec4(0.0, 0.0, 2.0, 1.0);	// beyond the far plane: clipped
	else
		gl_Position = ftetransform();
}
#endif
#ifdef FRAGMENT_SHADER
void main()
{
#ifndef GRASS
	vec2 roofdata = texture2D(s_roof, roofuv).rg;
	float roof = float(ZBASE) + dot(roofdata, vec2(65280.0, 255.0)) * (float(ZRANGE) / 65535.0);
	if (height + 3.0 < roof) discard;
#endif
	vec3 albedo = texture2D(s_snow, snowuv).rgb;
	gl_FragColor = vec4(albedo * maplight * e_colour.rgb, 1.0);
}
#endif
