!!ver 100 150
!!permu FRAMEBLEND
!!permu SKELETAL
!!permu FOG
!!samps 1

#include "sys/defs.h"
varying vec2 skin_uv;
varying vec3 skin_light;
#ifdef VERTEX_SHADER
#include "sys/skeletal.h"
void main()
{
	vec3 w, n, s, t;
	gl_Position = skeletaltransform_wnst(w, n, s, t);
	skin_uv = v_texcoord;
	float d = dot(normalize(n), e_light_dir);
	if (d < 0.0)
		d *= 13.0 / 44.0;
	// Keep the stock skin texture readable in deep shade, without lighting the glove or map.
	skin_light = max(vec3(0.35), e_light_ambient + d * e_light_mul);
}
#endif
#ifdef FRAGMENT_SHADER
#include "sys/fog.h"
void main()
{
	gl_FragColor = fog4(vec4(texture2D(s_t0, skin_uv).rgb * skin_light * e_colourident.rgb, e_colourident.a));
}
#endif
