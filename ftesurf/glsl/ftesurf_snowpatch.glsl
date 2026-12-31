!!ver 130
!!permu FOG
!!samps press=0
!!cvarf r_snow_sparkle

// P2287: deep snow on a start floor (cl_xmas.qc). models/gibs/winterweather/snowpatch.iqm is a 64x64 vertex
// grid with texcoords 0..1, one vertex a texel of the patch's texture: r = how far it is pressed
// (feet, ragdolls; it settles back), g/b = the floor's height (1/16 unit, + 2048) above the entity's
// origin, a = there is floor. e_glowmod = width, depth, snow thickness. The entity has no rotation.

#include "sys/defs.h"
#include "sys/fog.h"

varying vec3 lpos;
varying vec3 nrm;
varying float present;
varying float pressed;

#ifdef VERTEX_SHADER
float floorz(vec4 t)
{
	return (t.g * 65280.0 + t.b * 255.0) / 16.0 - 2048.0;
}

float heightAt(ivec2 c, ivec2 n)
{
	c = clamp(c, ivec2(0), n - 1);
	vec4 t = texelFetch(s_press, c, 0);
	vec2 uv = vec2(c) / vec2(n - 1);
	float edge = smoothstep(0.0, 0.1, min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y)));
	float lump = 0.85 + 0.15 * sin(uv.x * 23.0 + uv.y * 7.0) * sin(uv.y * 19.0 - uv.x * 5.0);
	return floorz(t) + 0.5 + e_glowmod.z * edge * lump * t.a * (1.0 - 0.85 * t.r);
}

void main()
{
	ivec2 n = textureSize(s_press, 0);
	ivec2 c = ivec2(floor(v_texcoord * vec2(n - 1) + 0.5));
	vec4 t = texelFetch(s_press, c, 0);
	vec2 cell = e_glowmod.xy / vec2(n - 1);
	float hx = heightAt(c + ivec2(1, 0), n) - heightAt(c - ivec2(1, 0), n);
	float hy = heightAt(c + ivec2(0, 1), n) - heightAt(c - ivec2(0, 1), n);
	nrm = normalize(vec3(-hx / (2.0 * cell.x), -hy / (2.0 * cell.y), 1.0));
	lpos = vec3(v_texcoord * e_glowmod.xy, heightAt(c, n));
	present = t.a;
	pressed = t.r;
	gl_Position = m_modelviewprojection * vec4(lpos, 1.0);
}
#endif

#ifdef FRAGMENT_SHADER
uniform float cvar_r_snow_sparkle;

float hash(vec2 p)
{
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p)
{
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void main()
{
	if (present < 0.5)
		discard;
	// Small drifts: the normal leans on two octaves of noise, so the sheet is not one flat white.
	vec2 q = lpos.xy * 0.09;
	float n1 = vnoise(q), n2 = vnoise(q * 3.7 + 11.0);
	vec2 lean = vec2(vnoise(q + vec2(0.35, 0.0)) - n1, vnoise(q + vec2(0.0, 0.35)) - n1) * 1.6
	          + vec2(vnoise(q * 3.7 + vec2(11.4, 11.0)) - n2, vnoise(q * 3.7 + vec2(11.0, 11.4)) - n2) * 0.5;
	vec3 n = normalize(nrm + vec3(-lean, 0.0) * (1.0 - pressed));
	vec3 v = normalize(e_eyepos - lpos);
	float diff = max(dot(n, normalize(e_light_dir)), 0.0);
	// Packed snow in a footprint reads denser and bluer.
	vec3 albedo = mix(vec3(0.84, 0.87, 0.92), vec3(0.62, 0.69, 0.80), clamp(pressed * 1.2, 0.0, 1.0));
	albedo *= 0.92 + 0.08 * n2;
	vec3 col = albedo * (e_light_ambient * 0.85 + e_light_mul * diff * 0.9);
	float rim = pow(1.0 - max(dot(n, v), 0.0), 3.0);
	col += albedo * e_light_ambient * rim * 0.25;
	// Glints: a few cells catch the light from where you stand.
	vec2 g = floor(lpos.xy * 1.6);
	float spark = step(0.992, hash(g + floor(v.xy * 9.0))) * (1.0 - pressed) * clamp(cvar_r_snow_sparkle, 0.0, 1.0);
	col += vec3(spark) * (0.4 + diff);
	gl_FragColor = fog4(vec4(col, 1.0));
}
#endif
