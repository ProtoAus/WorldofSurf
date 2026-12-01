#include "sys/defs.h"

varying vec2 uv;
varying vec4 tint;

#ifdef VERTEX_SHADER
void main(void)
{
	gl_Position = ftetransform();
	uv = v_texcoord;
	tint = v_colour;
}
#endif

#ifdef FRAGMENT_SHADER
void main(void)
{
	float r = length(uv * 2.0 - 1.0);
	float a = max(0.0, 1.0 - r);
	gl_FragColor = vec4(tint.rgb, tint.a * a * a);
}
#endif
