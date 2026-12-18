!!ver 130
!!permu FOG
!!samps mask=0
!!cvarf r_snow_range
!!cvarf r_snow_speed
!!cvarf r_snow_size
!!cvarf r_snow_density
!!cvarf r_snow_alpha
!!cvarf r_snow_sway
!!cvar3f r_snow_wind
!!cvar3f r_snow_colour
!!cvar3f r_snow_maskxy
!!cvar3f r_snow_maskz
!!cvarf r_snow_debug
!!cvarf r_snow_sparkle
!!cvarf r_snow_glint
!!cvarf r_snow_streak
!!cvarf r_snow_streaks=0
!!cvarf capture_snow_streaks_off=0
!!cvarf r_snow_streakmax
!!cvar3f r_snow_motion
!!cvar3f r_snow_spin
!!cvarf r_snow_px
!!cvarf r_snow_vh

// FTESURF_SNOW_TIERS: glowmod.x integer 2..4 selects a 16k group; 0/1 is the full field.

// P2293: ftesurf_snow.glsl's flakes (P1286/P2287; that file stays for older csprogs) with P2293's rolling mask: two
// texels a cell, x = 2 * (cell mod N): the first holds the height snow stops at (r high, g low, z + 32768) and b = the
// share of flakes kept; the second the height it starts at (the sky over the column, or 65535 none). A cell the
// eye's PVS cannot see is closed (stop 65535) by cl_snow.qc. Streaks follow the flake's screen motion from the eye's
// move AND turn (r_snow_spin, world rad/s), at most r_snow_streakmax pixels.

#include "sys/defs.h"
#include "sys/fog.h"

varying vec2 tc;
varying float fade;
varying float maskv;
varying float glint;

uniform float cvar_r_snow_range;
uniform float cvar_r_snow_speed;
uniform float cvar_r_snow_size;
uniform float cvar_r_snow_density;
uniform float cvar_r_snow_alpha;
uniform float cvar_r_snow_sway;
uniform vec3 cvar_r_snow_wind;
uniform vec3 cvar_r_snow_colour;
uniform vec3 cvar_r_snow_maskxy;	// rolling: the window's first cell x y, cell size; baked: x0 y0 cell
uniform vec3 cvar_r_snow_maskz;		// baked: z of 0, z range of 65535, 1; rolling: -32768 65535 2
uniform float cvar_r_snow_debug;
uniform float cvar_r_snow_sparkle;
uniform float cvar_r_snow_glint;
uniform float cvar_r_snow_streak;
uniform float cvar_r_snow_streaks;
uniform float cvar_capture_snow_streaks_off;
uniform float cvar_r_snow_streakmax;
uniform vec3 cvar_r_snow_motion;
uniform vec3 cvar_r_snow_spin;
uniform float cvar_r_snow_px;
uniform float cvar_r_snow_vh;

#ifdef VERTEX_SHADER
float hash(vec3 p)
{
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

float h16(vec4 t)
{
	return t.r * 65280.0 + t.g * 255.0;
}

void main()
{
	vec3 seed = fract(v_position.xyz * (1.0 / 2048.0) + 0.5 + e_glowmod);
	vec3 rnd = vec3(hash(seed), hash(seed.yzx + 3.1), hash(seed.zxy + 7.7));
	float rnd4 = hash(seed.zyx + 11.3);
	vec3 box = vec3(2.0, 2.0, 1.0) * max(cvar_r_snow_range, 64.0);
	float t = e_time;
	float ph = rnd.y * 6.2832;
	float fall = cvar_r_snow_speed * (0.7 + 0.6 * rnd.x);
	float wx = 0.6 + rnd.z, wy = 0.5 + rnd.x;
	vec3 s = seed * box + cvar_r_snow_wind * t;
	s.z -= t * fall;
	s.x += sin(t * wx + ph) * cvar_r_snow_sway;
	s.y += cos(t * wy + ph) * cvar_r_snow_sway;
	vec3 local = mod(s - e_origin, box) - box * 0.5;
	vec3 world = e_origin + local;
	vec3 vel = cvar_r_snow_wind + vec3(cos(t * wx + ph) * wx * cvar_r_snow_sway, -sin(t * wy + ph) * wy * cvar_r_snow_sway, -fall);

	maskv = 0.0;
	float a = 1.0 - smoothstep(0.6, 1.0, length(local.xy) / (box.x * 0.5));
	a *= 1.0 - smoothstep(0.7, 1.0, abs(local.z) / (box.z * 0.5));
	float group = floor(e_glowmod.x) - 2.0;
	a *= step(rnd.z, group >= 0.0 ? cvar_r_snow_density * 4.0 - group : cvar_r_snow_density);
	if (cvar_r_snow_maskz.z > 1.5)
	{
		vec2 cf = floor(world.xy / max(cvar_r_snow_maskxy.z, 1.0));
		vec2 rel = cf - cvar_r_snow_maskxy.xy;
		int n = textureSize(s_mask, 0).y;
		if (rel.x < 0.0 || rel.y < 0.0 || rel.x >= float(n) || rel.y >= float(n))
			maskv = 2.0;		// outside the window (r_snow_debug paints it red)
		else
		{
			ivec2 c = ivec2(mod(cf, vec2(n)));
			vec4 lo = texelFetch(s_mask, ivec2(c.x * 2, c.y), 0);
			vec4 hi = texelFetch(s_mask, ivec2(c.x * 2 + 1, c.y), 0);
			float bottom = cvar_r_snow_maskz.x + h16(lo);
			float top = cvar_r_snow_maskz.x + h16(hi);
			maskv = 1.0 - step(bottom, world.z);
			maskv = max(maskv, step(top, world.z));
			maskv = max(maskv, step(lo.b + 0.002, rnd4));
			a *= smoothstep(top, top - 64.0, world.z);	// out of the sky, not popping in under it
		}
		if (cvar_r_snow_debug == 0.0)
			a *= 1.0 - step(0.5, maskv);
	}
	else if (cvar_r_snow_maskz.z > 0.0)
	{
		ivec2 cl = ivec2(floor((world.xy - cvar_r_snow_maskxy.xy) / max(cvar_r_snow_maskxy.z, 1.0)));
		ivec2 ms = textureSize(s_mask, 0);
		if (cl.x >= 0 && cl.y >= 0 && cl.x < ms.x && cl.y < ms.y)
		{
			vec4 m = texelFetch(s_mask, cl, 0);
			float h = cvar_r_snow_maskz.x + h16(m) * (1.0 / 65535.0) * cvar_r_snow_maskz.y;
			maskv = h16(m) * (1.0 / 65535.0);
			if (cvar_r_snow_debug == 0.0)
				a *= step(h, world.z);
		}
	}
	vec4 vp = m_modelview * vec4(local, 1.0);
	float depth = max(-vp.z, 1.0);
	a *= smoothstep(4.0, 16.0, length(vp.xyz));

	float sp = clamp(cvar_r_snow_sparkle, 0.0, 1.0);
	float gl = clamp(cvar_r_snow_glint, 0.0, 1.0);
	float tw = 0.5 + 0.5 * sin(t * (1.5 + 4.0 * rnd4) + ph * 3.0);
	glint = sp * gl * pow(max(sin(t * (0.35 + 0.9 * rnd.x) + rnd4 * 61.0), 0.0), 48.0);
	float bright = mix(1.0, 0.6 + 0.4 * tw, sp) + glint;

	// view units a pixel at this depth (2 depth / (proj11 * height)); 0 without r_snow_vh
	float pxv = cvar_r_snow_vh > 0.0 ? 2.0 * depth / (m_projection[1][1] * cvar_r_snow_vh) : 0.0;
	// Streak: the flake's screen motion over r_snow_streak seconds -- the eye's move and turn (a point fixed in the
	// world sweeps by -spin x r in a turning view), and a quarter of its own fall, so a still view shows dots, not dashes.
	vec3 vrel = mat3(m_modelview) * (vel * 0.25 - cvar_r_snow_motion - cross(cvar_r_snow_spin, local));
	float shutter = cvar_r_snow_streaks > 0.0 && cvar_capture_snow_streaks_off == 0.0 ? cvar_r_snow_streak : 0.0;
	vec2 m = (vrel.xy + vp.xy * (vrel.z / depth)) * shutter;
	float len = min(length(m), depth * 0.35);
	if (pxv > 0.0 && cvar_r_snow_streakmax > 0.0)
		len = min(len, cvar_r_snow_streakmax * pxv);
	float size = cvar_r_snow_size * (0.6 + 0.8 * rnd.y) * (1.0 + 0.7 * glint);
	if (cvar_r_snow_px > 0.0 && pxv > 0.0)
		size = cvar_r_snow_px * (0.7 + 0.6 * rnd.y) * (1.0 + glint) * pxv;
	vec2 along = len > 0.01 ? normalize(m) : vec2(0.0, 1.0);
	vec2 across = vec2(-along.y, along.x);
	vec2 o = v_texcoord - 0.5;
	// A streak spreads the flake's light along its length, but not all of it, or it fades out at speed.
	fade = a * cvar_r_snow_alpha * min(bright, 1.6) * mix(1.0, sqrt(size / (size + len)), 0.75);
	tc = v_texcoord;
	if (a > 0.0)
		vp.xy += across * (o.x * size) + along * (o.y * (size + len) - len * 0.5);
	gl_Position = m_projection * vp;
}
#endif

#ifdef FRAGMENT_SHADER
void main()
{
	vec2 q = (tc - 0.5) * 2.0;
	float r = length(q);
	float a = fade * (1.0 - smoothstep(0.3, 1.0, r));
	a += fade * glint * max(0.0, 1.0 - 6.0 * min(abs(q.x), abs(q.y)) - r) * 0.5;
	if (a <= 0.004)
		discard;
	vec3 c = cvar_r_snow_colour * (1.0 + 0.3 * glint);
	vec3 dbg = maskv > 1.5 ? vec3(1.0, 0.0, 0.0) : (maskv > 0.5 ? vec3(1.0) : vec3(0.0, 1.0, 0.0));
	if (cvar_r_snow_maskz.z < 1.5) dbg = vec3(maskv);
	gl_FragColor = fog4blend(vec4(cvar_r_snow_debug != 0.0 ? dbg : c, min(a, 1.0)));
}
#endif
