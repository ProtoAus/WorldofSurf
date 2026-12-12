!!ver 130-450
!!cvarf r_xmas_grade
!!samps screen=0

// P2287: the Christmas colour grade, drawn through the engine's colour-correction stage
// (r_colourcorrection) on maps that carry no grade of their own (cl_xmas.qc decides). Cool shadows,
// candle-warm highlights, a little less saturation and a faint snowy lift. Line comments only.

#include "sys/defs.h"

varying vec2 texcoord;

#ifdef VERTEX_SHADER
void main ()
{
	// $sourcecolour is an FBO, the other way up from the screen (vmt/ccorrect.glsl).
	texcoord = vec2(v_texcoord.x, 1.0 - v_texcoord.y);
	gl_Position = ftetransform();
}
#endif

#ifdef FRAGMENT_SHADER
uniform float cvar_r_xmas_grade;

void main (void)
{
	vec4 scene = texture2D(s_screen, texcoord);
	vec3 c = clamp(scene.rgb, 0.0, 1.0);
	vec3 lw = vec3(0.2126, 0.7152, 0.0722);
	float l = dot(c, lw);
	vec3 g = c * mix(vec3(0.90, 0.96, 1.07), vec3(1.04, 1.0, 0.95), smoothstep(0.45, 0.95, l));
	g = mix(vec3(dot(g, lw)), g, 0.9);
	g += (1.0 - g) * vec3(0.025, 0.03, 0.04);
	gl_FragColor = vec4(mix(c, clamp(g, 0.0, 1.0), clamp(cvar_r_xmas_grade, 0.0, 1.0)), scene.a);
}
#endif
