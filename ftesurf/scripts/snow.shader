// FTESurf P1286: the snow event's flakes (models/christmas/flakes.iqm names this material; a surface whose
// material resolves to no shader is dropped before .forceshader is read). Snow everywhere uses this
// base material. Outdoor snow uses the live rolling mask through .forceshader.
ftesurf_snow
{
	sort additive
	cull disable
	nomipmaps
	nopicmip
	{
		program ftesurf_snow
		map $blackimage
		blendfunc blend
		rgbgen const 1 1 1
	}
}
