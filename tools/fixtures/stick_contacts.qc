// Disposable SSQC tests only; no references or commands in the ship manifest.
// Include immediately after #include "sv_stick.qc" in a test copy of sv_player.
// From a test command on a clear, level floor call Stick_Validate(self).
void(entity actor) Stick_Validate =
{
	local entity e;
	local float errors;
	local vector mid, dir, f, r, u;
	errors = 0;
	f = v_forward; r = v_right; u = v_up;
	e = spawn();
	e.classname = "player"; e.movetype = MOVETYPE_WALK; e.run_inserver = TRUE;
	e.mins = '-16 -16 0'; e.maxs = '16 16 62';
	e.origin = '57 0 0';
	mid = '14 0 45'; dir = '1 0 0';
	// Torso; empty hull corner beside helmet; helmet; duck under; boot; arm.
	if (Stick_Body(e, e.origin, mid, dir, 58, FS_WEAPON_BAT) >= STICK_MISS) errors += 1;
	if (Stick_Body(e, e.origin, '14 15 60', dir, 58, FS_WEAPON_BAT) != STICK_MISS) errors += 2;
	if (Stick_Body(e, e.origin, '14 0 60', dir, 58, FS_WEAPON_BAT) >= STICK_MISS) errors += 4;
	e.maxs_z = 45;
	if (Stick_Body(e, e.origin, '14 0 60', dir, 58, FS_WEAPON_BAT) != STICK_MISS) errors += 8;
	if (Stick_Body(e, e.origin, '14 5 10', dir, 58, FS_WEAPON_BAT) >= STICK_MISS) errors += 16;
	if (Stick_Body(e, e.origin, '14 11 31', dir, 58, FS_WEAPON_BAT) >= STICK_MISS) errors += 32;
	e.maxs_z = 62; e.origin_x = 102;
	if (Stick_Body(e, e.origin, mid, dir, Stick_Length(FS_WEAPON_BAT) - STICK_HAND, FS_WEAPON_BAT) != STICK_MISS ||
	    Stick_Body(e, e.origin, mid, dir, Stick_Length(FS_WEAPON_STICK) - STICK_HAND, FS_WEAPON_STICK) >= STICK_MISS) errors += 64;
	e.origin_x = 145;
	if (Stick_Body(e, e.origin, mid, dir, Stick_Length(FS_WEAPON_STICK) - STICK_HAND, FS_WEAPON_STICK) != STICK_MISS ||
	    Stick_Body(e, e.origin, mid, dir, Stick_Length(FS_WEAPON_ADMINSTICK) - STICK_HAND, FS_WEAPON_ADMINSTICK) >= STICK_MISS) errors += 128;
	e.origin_x = 190;
	if (Stick_Body(e, e.origin, mid, dir, Stick_Length(FS_WEAPON_ADMINSTICK) - STICK_HAND, FS_WEAPON_ADMINSTICK) != STICK_MISS) errors += 256;
	if (!Stick_Playing(e)) errors += 512;
	e.run_t_state = TS_RUNNING;
	if (Stick_Playing(e)) errors += 1024;
	e.run_t_state = 0; e.run_pmhold = TRUE;
	if (Stick_Playing(e)) errors += 2048;
	if (Stick_Yaw(0.14, 0) >= 0 || Stick_Yaw(0.14, 1) <= 0 || Stick_Yaw(0.33, 0) < 20 || Stick_Yaw(0.33, 1) > -20) errors += 4096;
	// P2457: shouldered at rest, right to left through a level window, mirrored on the other button.
	dir = Stick_Frame(FS_WEAPON_BAT, 0, 0, 30, mid, f);
	if (dir_x > -50 || fabs(dir_y) < 150 || mid_y > -5 || f_z) errors += 16384;
	dir = Stick_Frame(FS_WEAPON_BAT, STICK_WINDUP + 0.02, 0, 0, mid, f);
	r = Stick_Frame(FS_WEAPON_BAT, STICK_WINDUP + 0.02, 1, 0, mid, f);
	if (dir_y > -40 || r_y < 40 || fabs(dir_x) > 10 || fabs(r_x) > 10) errors += 32768;
	dir = Stick_Frame(FS_WEAPON_BAT, STICK_WINDUP + STICK_DRIVE - 0.02, 0, 30, mid, f);
	if (dir_y < 40 || fabs(dir_x - 30) > 10 || f_z < 1) errors += 65536;
	dir = Stick_Frame(FS_WEAPON_STICK, STICK_SWING, 1, 0, mid, f);
	u = Stick_Frame(FS_WEAPON_BAT, 0, 0, 0, mid, f);
	if (vlen(dir - u) > 0.01) errors += 131072;
	mid = Stick_Chest(actor);
	if (!Stick_Clear(actor, mid, mid + '40 0 0') || Stick_Clear(actor, mid, mid - '0 0 200')) errors += 8192;
	remove(e);
	v_forward = f; v_right = r; v_up = u;
	sprint(actor, PRINT_HIGH, sprintf("MATH: %s errors %g\n", errors ? "FAIL" : "PASS", errors));
};
