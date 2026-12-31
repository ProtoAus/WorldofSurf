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
!!cvarf r_snow_streak
!!cvarf r_snow_streaks=0
!!cvarf capture_snow_streaks_off=0
!!cvar3f r_snow_motion
!!cvarf r_snow_px
!!cvarf r_snow_vh

// FTESURF_SNOW_TIERS: glowmod.x integer 2..4 selects a 16k group; 0/1 is the full field.

// FTESurf P1286: the snow event's flakes. models/christmas/flakes.iqm is seeds only (tools/snowflakes.py):
// each flake is one position and three corners. Here it falls, sways and drifts by e_time, wraps into a
// box round e_origin (cl_snow.qc keeps the entity on the eye), and its corners open into a
// camera-facing triangle that holds the round flake -- no CPU per flake.
// Masks (r_snow_maskz.z): 1 = baked (tools/snowmask.py): per cell the top of the highest solid under the
// sky, 16 bits in r (high) and g (low); a flake below it is under a roof. 2 = P2287's rolling mask:
// r_snow_maskxy = the window's first cell x y and the cell size, texel = world cell mod the texture size,
// the same 16 bits = the height snow stops at + 32768 (r_snow_maskz.x = -32768); b = the share of flakes kept. P2287 also twinkles each flake and stretches it along its motion relative to the eye
// (r_snow_motion), so at surf speed the flakes streak past.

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
uniform vec3 cvar_r_snow_maskxy;	// a 3f, as !!cvar4f uploads 3 (gl_backend.c SP_CVAR4F)
uniform vec3 cvar_r_snow_maskz;		// baked: z of value 0, z range of 65535, 1; rolling: 0 0 2
uniform float cvar_r_snow_debug;		// 1: a flake shows the mask value it read (white = high roof)
uniform float cvar_r_snow_sparkle;
uniform float cvar_r_snow_streak;
uniform float cvar_r_snow_streaks;
uniform float cvar_capture_snow_streaks_off;
uniform vec3 cvar_r_snow_motion;
uniform float cvar_r_snow_px;		// P2287: flake size in screen pixels (0: r_snow_size world units, the old look)
uniform float cvar_r_snow_vh;		// the view's height in pixels (cl_snow.qc)

#ifdef VERTEX_SHADER
float hash(vec3 p)
{
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

void main()
{
	// A second layer (cl_snow.qc) draws the same seeds shifted by e_glowmod, so twice the flakes.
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
	// d/dt of s above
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
		ivec2 ms = textureSize(s_mask, 0);
		if (rel.x < 0.0 || rel.y < 0.0 || rel.x >= float(ms.x) || rel.y >= float(ms.y))
			maskv = 2.0;		// outside the window: hidden (r_snow_debug paints it red)
		else
		{
			vec4 m = texelFetch(s_mask, ivec2(mod(cf, vec2(ms))), 0);
			maskv = 1.0 - step(cvar_r_snow_maskz.x + m.r * 65280.0 + m.g * 255.0, world.z);	// 1 below the stop height
			maskv = max(maskv, step(m.b + 0.002, rnd4));	// b = the share of flakes kept (half under glass)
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
			float h = cvar_r_snow_maskz.x + (m.r * 65280.0 + m.g * 255.0) * (1.0 / 65535.0) * cvar_r_snow_maskz.y;
			maskv = (m.r * 65280.0 + m.g * 255.0) * (1.0 / 65535.0);
			if (cvar_r_snow_debug == 0.0)
				a *= step(h, world.z);
		}
	}
	vec4 vp = m_modelview * vec4(local, 1.0);
	float depth = max(-vp.z, 1.0);
	a *= smoothstep(4.0, 16.0, length(vp.xyz));	// nothing right at the lens

	// Twinkle: a slow shimmer on every flake and, now and then, a short bright glint.
	float sp = clamp(cvar_r_snow_sparkle, 0.0, 1.0);
	float tw = 0.5 + 0.5 * sin(t * (1.5 + 4.0 * rnd4) + ph * 3.0);
	glint = sp * pow(max(sin(t * (0.35 + 0.9 * rnd.x) + rnd4 * 61.0), 0.0), 48.0);
	float bright = mix(1.0, 0.6 + 0.4 * tw, sp) + glint;

	// Streak: the flake's motion across the screen over r_snow_streak seconds, in view units at its depth.
	vec3 vrel = mat3(m_modelview) * (vel - cvar_r_snow_motion);
	float shutter = cvar_r_snow_streaks > 0.0 && cvar_capture_snow_streaks_off == 0.0 ? cvar_r_snow_streak : 0.0;
	vec2 m = (vrel.xy + vp.xy * (vrel.z / depth)) * shutter;
	float len = min(length(m), depth * 0.35);
	// Glitter: a fixed 1-3 pixels at any distance (view units per pixel = 2 depth / (proj11 * height)).
	float size = cvar_r_snow_size * (0.6 + 0.8 * rnd.y) * (1.0 + 0.7 * glint);
	if (cvar_r_snow_px > 0.0 && cvar_r_snow_vh > 0.0)
		size = cvar_r_snow_px * (0.6 + 0.9 * rnd.y) * (1.0 + 1.6 * glint) * 2.0 * depth / (m_projection[1][1] * cvar_r_snow_vh);
	vec2 along = len > 0.01 ? normalize(m) : vec2(0.0, 1.0);
	vec2 across = vec2(-along.y, along.x);
	vec2 o = v_texcoord - 0.5;
	fade = a * cvar_r_snow_alpha * min(bright, 1.6) * mix(1.0, size / (size + len), 0.8);
	tc = v_texcoord;
	if (a > 0.0)	// else all three corners stay on the seed: no fragments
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
	// A glinting flake gets four soft rays.
	a += fade * glint * max(0.0, 1.0 - 6.0 * min(abs(q.x), abs(q.y)) - r) * 0.8;
	if (a <= 0.004)
		discard;
	vec3 c = cvar_r_snow_colour * (1.0 + 0.35 * glint);
	vec3 dbg = maskv > 1.5 ? vec3(1.0, 0.0, 0.0) : (maskv > 0.5 ? vec3(1.0) : vec3(0.0, 1.0, 0.0));
	if (cvar_r_snow_maskz.z < 1.5) dbg = vec3(maskv);
	gl_FragColor = fog4blend(vec4(cvar_r_snow_debug != 0.0 ? dbg : c, min(a, 1.0)));
}
#endif
