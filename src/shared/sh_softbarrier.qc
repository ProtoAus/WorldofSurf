// P2305: CS:GO's trigger_softbarrier (CTriggerSoftBarrier in csgo/bin/server.so), shared by sv_entities.qc and
// cl_triggers.qc so the server and the prediction mirror cannot drift.
// Spawn: FRONT is the brush face most along pushdir, BACK the one most against it, each kept as an inward normal and
// a point. Source reads them off the model's faces; these come off the model's box, which matches them when the
// entity is unrotated and pushdir axial (surf_beyond2's arcs: their only horizontal faces are the box's top and
// bottom at +-448). No front or back: Source removes the barrier, and so do we.
// Touch: t = depth from the front (0) to the back (1); f = Bias(t, 0.2) = t^2.321936 (mathlib); of the velocity
// against n = normalize((fn + bn) * f - fn), the share f is removed. It never adds speed and leaves the velocity
// across n alone, so pushdir up holds a faller near the bottom face and keeps every unit of horizontal speed.
.vector sb_fn, sb_fp, sb_bn, sb_bp;
float sb_t, sb_f;           // the last SB_Vel's depth and share (debug prints)
float sb_skew;              // the last SB_Planes: rotated entity or non-axial pushdir, so the box is a stand-in

float(entity e, vector pushang) SB_Planes =
{
	local vector p, n, lo, hi;
	local float i, d, best, worst;

	makevectors(pushang);
	p = v_forward;
	sb_skew = (e.angles != '0 0 0' || max(fabs(p_x), fabs(p_y), fabs(p_z)) < 0.9999);
	// The brush loader spreads a submodel's bounds by a unit (mod_vbsp.c, "spread the mins / maxs by a pixel")
	// and setmodel copies them; absmin/absmax add another.
	lo = e.origin + e.mins + '1 1 1';
	hi = e.origin + e.maxs - '1 1 1';
	best = worst = 0;
	for (i = 0; i < 6; i = i + 1)
	{
		if (i == 0)      n = '1 0 0';
		else if (i == 1) n = '-1 0 0';
		else if (i == 2) n = '0 1 0';
		else if (i == 3) n = '0 -1 0';
		else if (i == 4) n = '0 0 1';
		else             n = '0 0 -1';
		d = n * p;
		if (d > best)
		{
			best = d;
			e.sb_fn = -n;
			e.sb_fp = (i & 1) ? lo : hi;
		}
		if (d < worst)
		{
			worst = d;
			e.sb_bn = -n;
			e.sb_bp = (i & 1) ? lo : hi;
		}
	}
	return (best > 0 && worst < 0);
};

vector(entity e, vector vel, vector org) SB_Vel =
{
	local float df, db, d;
	local vector n;

	df = (org - e.sb_fp) * e.sb_fn;
	db = (org - e.sb_bp) * e.sb_bn;
	sb_t = bound(0, df / max(df + db, 0.0001), 1);
	sb_f = pow(sb_t, 2.321936);
	n = normalize((e.sb_fn + e.sb_bn) * sb_f - e.sb_fn);
	d = vel * n;
	if (d < 0)
		vel = vel - n * (sb_f * d);
	return vel;
};
