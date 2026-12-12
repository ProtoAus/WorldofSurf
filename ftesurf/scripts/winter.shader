// P1302: namespaced CC0 holiday palette, ordinary lit static models.
models/christmas/holiday
{
	{
		map models/christmas/palette.png
		rgbgen lightingdiffuse
	}
}

ftesurf_mist
{
	sort blend
	cull disable
	{
		program ftesurf_mist
		map $nosrgb:models/christmas/mist-noise.png
		blendfunc blend
		rgbgen entity
		alphagen entity
	}
}

// P2287: the Christmas colour grade, named in r_colourcorrection by cl_xmas.qc on maps without a grade.
ftesurf/xmasgrade
{
	program ftesurf_xmasgrade
	{
		map $sourcecolour
		nodepthtest
	}
}
