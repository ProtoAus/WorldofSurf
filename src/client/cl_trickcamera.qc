// P2612: render-only. The recording never owns input angles or a live avatar.
entity trcam_runner;

void() TrCam_Clear =
{
	if (!trcam_runner) return;
	if (trcam_runner.skeletonindex) skel_delete(trcam_runner.skeletonindex);
	remove(trcam_runner);
	trcam_runner = world;
};

void(float mode, vector pos, vector ang, float duck) TrCam_View =
{
	local vector eye, feet;
	local float h;
	if (mode != 1 && mode != 2) return;
	feet = QP_Feet(pos, duck);
	h = serverkeyfloat(duck ? "pm_duckviewheight" : "pm_viewheight");
	if (h <= 0) h = duck ? 47 : 64;
	eye = feet + [0, 0, Line_ClipEye(feet, h, duck)];
	if (mode == 2)
	{
		// Trace each sample independently so a cut or seek cannot carry the old arm.
		ang = [bound(8, ang_x, 55), ang_y, 0];
		makevectors(ang);
		tracebox(eye, '-6 -6 -6', '6 6 6', eye - v_forward * 128,
		         MOVE_NOMONSTERS | 512 /* MOVE_HITPROPS */, world);
		if (!trace_startsolid && !trace_allsolid)
			eye -= v_forward * max(0, 128 * trace_fraction - 1);
	}
	setproperty(VF_ORIGIN, eye);
	setproperty(VF_ANGLES, ang);
	setproperty(VF_DRAWCROSSHAIR, 0);
};

// Depth-tested, tapered ribbons for installs without a player rig.
void(vector a, vector b, float wa, float wb, vector col, float opacity) TrCam_Strip =
{
	local vector side;
	side = normalize(crossproduct(b - a, getproperty(VF_ORIGIN) - a));
	R_BeginPolygon("", DRAWFLAG_TWOSIDED);
	R_PolygonVertex(a - side * wa, '0 0 0', col, opacity);
	R_PolygonVertex(a + side * wa, '0 0 0', col, opacity);
	R_PolygonVertex(b + side * wb, '0 0 0', col, opacity);
	R_PolygonVertex(b - side * wb, '0 0 0', col, opacity);
	R_EndPolygon();
};

void(vector feet, vector ang, float duck, vector col, float opacity) TrCam_Silhouette =
{
	local vector hip, chest, head, knee, boot, arm, tip, bright;
	local float s, lean;
	makevectors([0, ang_y, 0]);
	lean = 3 * sin(cltime * 3);
	bright = col * 0.4 + '0.6 0.6 0.6';
	hip = feet + [0, 0, 31 - 14 * duck] - v_forward * 3;
	chest = hip + [0, 0, 22 - 6 * duck] + v_forward * (6 + duck * 4) + v_right * lean;
	head = chest + '0 0 10' + v_forward * 3;
	TrCam_Strip(hip, chest, 6, 10, col, opacity);
	TrCam_Strip(head - '0 0 6', head + '0 0 6', 5, 6, bright, opacity);
	tip = v_forward * 15 + v_right * 10;
	for (s = -1; s <= 1; s += 2)
	{
		boot = feet + tip * (s * 0.65) + '0 0 3';
		knee = (hip + boot) * 0.5 + v_forward * (6 + 5 * duck);
		TrCam_Strip(hip, knee, 5, 4, col, opacity);
		TrCam_Strip(knee, boot, 4, 3, col, opacity);
		arm = chest + v_right * (s * 7);
		TrCam_Strip(arm, arm + s * (v_right * 17 + v_forward * 10) + [0, 0, s * lean - 7], 4, 2, col, opacity);
		TrCam_Strip(feet + '0 0 2', feet + tip * s + '0 0 4', 2, 1, bright, opacity);
	}
};

void(vector pos, vector ang, float duck, vector col, float chase, float grounded) TrCam_Body =
{
	local vector feet, eye;
	local float dist, opacity;
	feet = QP_Feet(pos, duck);
	eye = getproperty(VF_ORIGIN);
	dist = vlen(eye - (feet + [0, 0, bound(0, eye_z - feet_z, duck ? 47 : 64)]));
	opacity = chase ? 0.78 * bound(0, (dist - 18) / 24, 1) : 0.55 * bound(0, (dist - 32) / 80, 1);
	if (trcam_runner)
		if (trcam_runner.modelindex != qp_mi) TrCam_Clear();
	if (opacity <= 0) return; // FTE treats alpha zero as opaque.
	if (!qp_mi)
	{
		TrCam_Silhouette(feet, ang, duck, col, opacity);
		return;
	}
	if (!trcam_runner) trcam_runner = spawn();
	// P2631: the recording's own ground contact (older lines carry 0: airborne), silent.
	QP_Pose(trcam_runner, feet, ang, grounded, duck, FALSE, FALSE);
	trcam_runner.colormod = col;
	trcam_runner.alpha = opacity;
	addentity(trcam_runner);
	if (!qp_ragman) RM_ShowProp(trcam_runner);     // P2914: Quake's gun, no longer part of the body
};
