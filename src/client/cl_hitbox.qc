/*
  P2495 hitboxes: `hitboxes` (or hud_hitboxes 1) draws what the server's bat and bomb tests use, in the world,
  depth-tested, on any map. Players: the movement box (white) and the bat's body capsules (yellow, as
  sv_stick.qc Stick_Body builds them from the hull). The bat: the volume a swing's contact phase swept (cyan),
  rebuilt from each server frame's own inputs (HB_EV_STEP); a hit's shaft and point (red, HB_EV_SWEEP).
  Baseballs and the bomb: their boxes (sv_battle.qc 3, sv_bomb.qc 7); while the bomb flies, the box it reaches
  a hunted player in (body + 9, red) and your swing reach (green). The last swing at the bomb's verdict
  (HB_EV_SWING): where the server judged it and why.
*/
#define HB_SWEEPS 256
float hb_on, hb_sent, hb_sentok;
vector hb_mn, hb_mx;
vector hb_cam;
vector hb_sg[HB_SWEEPS], hb_st[HB_SWEEPS], hb_sa[HB_SWEEPS], hb_sn[HB_SWEEPS];
float hb_sat[HB_SWEEPS], hb_shit[HB_SWEEPS], hb_sw[HB_SWEEPS], hb_sp[HB_SWEEPS], hb_si;
float hb_sl[HB_SWEEPS];                 // the sample before it in its swing, or -1
float hb_pi[QP_NET_SLOTS + 1], hb_pshot[QP_NET_SLOTS + 1], hb_pt[QP_NET_SLOTS + 1];     // by swinger: last sample, its swing, its age
float hb_vwhy, hb_vd, hb_vreach, hb_vat;
vector hb_vc, hb_vw;

void() HB_Init =
{
	registercvar("hud_hitboxes", "0");
	registercommand("hitboxes");
};

float(float argc) HB_ConsoleCommand =
{
	if (strcmp(argv(0), "hitboxes")) return FALSE;
	cvar_set("hud_hitboxes", cvar("hud_hitboxes") ? "0" : "1");
	print(cvar("hud_hitboxes") ? "hitboxes on: players' boxes and bat capsules, bat sweeps, ball and bomb sizes\n" : "hitboxes off\n");
	return TRUE;
};

// The server sends sweeps and verdicts only to a reader that says so (userinfo _hitboxes).
void() HB_Frame =
{
	local float on;                 // a named local: a frame of temporaries only can sit on globals (tools/qcframes.py)
	on = (cvar("hud_hitboxes") != 0);
	hb_on = on;
	if (hb_sentok) if (on == hb_sent) return;
	hb_sentok = TRUE;
	hb_sent = on;
	if (checkbuiltin(setlocaluserinfo)) setlocaluserinfo(0, "_hitboxes", on ? "2" : "0");
	else localcmd(sprintf("setinfo _hitboxes %g\n", on * 2));
};

float(float p, float w, float hit, vector grip, vector tip, float prior) HB_Keep =
{
	local float i;
	local vector n;
	i = hb_si;
	hb_si = (hb_si + 1) % HB_SWEEPS;
	// the slab's face, kept a sample so the next slab starts on this one's edge
	n = '0 0 1';
	if (prior >= 0)
	{
		n = normalize(crossproduct(normalize(tip - grip), tip - hb_st[prior]));
		if (vlen(n) < 0.5) n = (hb_sl[prior] >= 0) ? hb_sn[prior] : '0 0 1';
		else if (hb_sl[prior] >= 0) if (n * hb_sn[prior] < 0) n = -n;
	}
	hb_sn[i] = n;
	hb_sp[i] = p;
	hb_sw[i] = w;
	hb_shit[i] = hit;
	hb_sg[i] = grip;
	hb_st[i] = tip;
	hb_sl[i] = prior;
	hb_sat[i] = time;
	return i;
};

// Lex 23 Dec ("massive gaps"): a server frame of a swing. Stick_Sample's shafts between its first and last age are
// worked out here from the same inputs and joined to the swing's last one, over a lost packet too.
void() HB_StepEvent =
{
	local float p, w, alt, shot, steps, i, n, f, prior;
	local vector chest, delta, look, turn, span, grip, angle, body;
	p = readbyte();
	w = readbyte();
	alt = (w >= 128);
	w = w & 127;
	shot = readbyte();
	steps = readbyte();
	chest_x = readfloat(); chest_y = readfloat(); chest_z = readfloat();
	delta_x = readfloat(); delta_y = readfloat(); delta_z = readfloat();
	look_x = readfloat(); look_y = readfloat(); look_z = 0;
	turn_x = readfloat(); turn_y = readfloat(); turn_z = 0;
	span_x = readfloat(); span_y = readfloat(); span_z = 0;
	if (!Stick_IsWeapon(w) || p < 1 || p > QP_NET_SLOTS) return;
	prior = -1;
	if (hb_pshot[p] == shot) if (hb_pt[p] <= span_x + 0.001) prior = hb_pi[p];
	if (prior >= 0) if (hb_sp[prior] != p || time - hb_sat[prior] > 0.5) prior = -1;
	n = bound(1, ceil(steps / 3), 6);
	for (i = (prior >= 0 && span_x - hb_pt[p] < 0.001) ? 1 : 0; i <= n; i += 1)
	{
		f = i / n;
		angle = Stick_Frame(w, span_x + (span_y - span_x) * f, alt, look_x + turn_x * f, grip, body);
		makevectors([0, look_y + turn_y * f, 0]);
		grip = chest + delta * f + v_forward * grip_x - v_right * grip_y + v_up * grip_z;
		makevectors([angle_x, look_y + turn_y * f + angle_y, 0]);
		prior = HB_Keep(p, w, FALSE, grip, grip + v_forward * (Stick_Length(w) - STICK_HAND), prior);
	}
	hb_pi[p] = prior;
	hb_pshot[p] = shot;
	hb_pt[p] = span_y;
	if (cvar("developer") >= 2) print(sprintf("hitboxes: swing %g of %g from %.3f to %.3f, %g steps, joined %g\n", shot, p, span_x, span_y, steps, hb_sl[prior] >= 0));
};

void(float t) HB_Event =
{
	local float p, w, hit, i;
	local vector g, v;
	if (t == HB_EV_STEP) { HB_StepEvent(); return; }
	if (t == HB_EV_SWEEP)
	{
		p = readbyte();                 // the swinger, entnum
		w = readbyte();
		hit = readbyte();
		g_x = readfloat(); g_y = readfloat(); g_z = readfloat();
		v_x = readfloat(); v_y = readfloat(); v_z = readfloat();
		i = HB_Keep(p, w, hit, g, v, -1);
		v_x = readfloat(); v_y = readfloat(); v_z = readfloat(); hb_sa[i] = v;
		return;
	}
	hb_vwhy = readbyte();
	hb_vd = readshort();
	hb_vreach = readshort();
	hb_vc_x = readfloat(); hb_vc_y = readfloat(); hb_vc_z = readfloat();
	hb_vw_x = readfloat(); hb_vw_y = readfloat(); hb_vw_z = readfloat();
	hb_vat = time;
	if (cvar("developer") >= 2) print(sprintf("hitboxes: swing at the bomb judged %g (HB_SW_*), %g away, reach %g\n", hb_vwhy, hb_vd, hb_vreach));
};

// ---- drawing: thin camera-facing quads, both windings (Vulkan culls a TWOSIDED one wound away) ----------
void(vector a, vector b, vector col) HB_Line =
{
	local vector h;
	h = crossproduct(b - a, hb_cam - a);
	if (vlen(h) < 0.0001) return;
	h = normalize(h) * max(0.12, vlen(a - hb_cam) * 0.0016);    // about the same width on screen at any distance
	R_BeginPolygon("", DRAWFLAG_TWOSIDED);
	R_PolygonVertex(a - h, '0 0 0', col, 1); R_PolygonVertex(a + h, '0 0 0', col, 1);
	R_PolygonVertex(b + h, '0 0 0', col, 1); R_PolygonVertex(b - h, '0 0 0', col, 1);
	R_EndPolygon();
	R_BeginPolygon("", DRAWFLAG_TWOSIDED);
	R_PolygonVertex(b - h, '0 0 0', col, 1); R_PolygonVertex(b + h, '0 0 0', col, 1);
	R_PolygonVertex(a + h, '0 0 0', col, 1); R_PolygonVertex(a - h, '0 0 0', col, 1);
	R_EndPolygon();
};

void(vector a, vector b, vector c, vector d, vector col, float alpha) HB_Face =
{
	R_BeginPolygon("", DRAWFLAG_TWOSIDED);
	R_PolygonVertex(a, '0 0 0', col, alpha); R_PolygonVertex(b, '0 0 0', col, alpha);
	R_PolygonVertex(c, '0 0 0', col, alpha); R_PolygonVertex(d, '0 0 0', col, alpha);
	R_EndPolygon();
	R_BeginPolygon("", DRAWFLAG_TWOSIDED);
	R_PolygonVertex(d, '0 0 0', col, alpha); R_PolygonVertex(c, '0 0 0', col, alpha);
	R_PolygonVertex(b, '0 0 0', col, alpha); R_PolygonVertex(a, '0 0 0', col, alpha);
	R_EndPolygon();
};

void(vector mn, vector mx, vector col) HB_Box =
{
	HB_Line(mn, [mx_x, mn_y, mn_z], col); HB_Line([mx_x, mn_y, mn_z], [mx_x, mx_y, mn_z], col);
	HB_Line([mx_x, mx_y, mn_z], [mn_x, mx_y, mn_z], col); HB_Line([mn_x, mx_y, mn_z], mn, col);
	HB_Line([mn_x, mn_y, mx_z], [mx_x, mn_y, mx_z], col); HB_Line([mx_x, mn_y, mx_z], mx, col);
	HB_Line(mx, [mn_x, mx_y, mx_z], col); HB_Line([mn_x, mx_y, mx_z], [mn_x, mn_y, mx_z], col);
	HB_Line(mn, [mn_x, mn_y, mx_z], col); HB_Line([mx_x, mn_y, mn_z], [mx_x, mn_y, mx_z], col);
	HB_Line([mx_x, mx_y, mn_z], mx, col); HB_Line([mn_x, mx_y, mn_z], [mn_x, mx_y, mx_z], col);
};

// An arc from a0 to a1 radians about c in the u-v plane, n segments.
void(vector c, vector u, vector v, float r, vector col, float n, float a0, float a1) HB_Arc =
{
	local float i, b0, b1;
	for (i = 0; i < n; i += 1)
	{
		b0 = a0 + (a1 - a0) * (i / n); b1 = a0 + (a1 - a0) * ((i + 1) / n);
		HB_Line(c + (u * cos(b0) + v * sin(b0)) * r, c + (u * cos(b1) + v * sin(b1)) * r, col);
	}
};
void(vector c, vector u, vector v, float r, vector col, float n) HB_Circle = { HB_Arc(c, u, v, r, col, n, 0, 6.2832); };

// A vertical capsule from base up `height`, radius r (Stick_Capsule's shape); height 0 is a sphere.
void(vector base, float height, float r, vector col) HB_Capsule =
{
	local vector top;
	top = base + [0, 0, height];
	HB_Circle(base, '1 0 0', '0 1 0', r, col, 12);
	HB_Circle(top, '1 0 0', '0 1 0', r, col, 12);
	HB_Arc(base, '1 0 0', '0 0 1', r, col, 6, 3.1416, 6.2832);     // the round ends, side on, in both planes:
	HB_Arc(base, '0 1 0', '0 0 1', r, col, 6, 3.1416, 6.2832);     // the test reaches r past each end
	HB_Arc(top, '1 0 0', '0 0 1', r, col, 6, 0, 3.1416);
	HB_Arc(top, '0 1 0', '0 0 1', r, col, 6, 0, 3.1416);
	if (height <= 0) return;
	HB_Line(base + '1 0 0' * r, top + '1 0 0' * r, col); HB_Line(base - '1 0 0' * r, top - '1 0 0' * r, col);
	HB_Line(base + '0 1 0' * r, top + '0 1 0' * r, col); HB_Line(base - '0 1 0' * r, top - '0 1 0' * r, col);
};

// The player hull on this lobby (as QP_Refresh reads it): hb_mn, hb_mx about the origin; its height.
float(float duck) HB_Hull =
{
	local float h;
	if (qp_centered) { h = duck ? 36 : 72; hb_mn = [-16, -16, -h * 0.5]; hb_mx = [16, 16, h * 0.5]; return h; }
	h = serverkeyfloat(duck ? "pm_duckheight" : "pm_standheight");
	if (h <= 0) h = duck ? 45 : 62;
	hb_mn = '-16 -16 0'; hb_mx = [16, 16, h];
	return h;
};

// P2540: a capsule from a to b (a sphere when they meet), Stick_Segment's shape.
void(vector a, vector b, float r, vector col) HB_Segment =
{
	local vector ax, u, v;
	ax = b - a;
	if (ax * ax < 0.0001)
	{
		HB_Circle(a, '1 0 0', '0 1 0', r, col, 12); HB_Circle(a, '1 0 0', '0 0 1', r, col, 12); HB_Circle(a, '0 1 0', '0 0 1', r, col, 12);
		return;
	}
	ax = normalize(ax);
	u = crossproduct(ax, fabs(ax_z) < 0.9 ? '0 0 1' : '1 0 0');
	u = normalize(u);
	v = crossproduct(ax, u);
	HB_Circle(a, u, v, r, col, 10); HB_Circle(b, u, v, r, col, 10);
	HB_Arc(a, u, -ax, r, col, 5, 0, 3.1416); HB_Arc(a, v, -ax, r, col, 5, 0, 3.1416);
	HB_Arc(b, u, ax, r, col, 5, 0, 3.1416); HB_Arc(b, v, ax, r, col, 5, 0, 3.1416);
	HB_Line(a + u * r, b + u * r, col); HB_Line(a - u * r, b - u * r, col);
	HB_Line(a + v * r, b + v * r, col); HB_Line(a - v * r, b - v * r, col);
};

// A player's hull and the stick's body pieces as sv_stick.qc Stick_BodyHit tests them; seat: a dizzy body sat
// on the floor (P2512, change both). P2540: pose = [air, ride, pitch], n the ramp, swing [stick, age, alt].
void(vector org, float duck, float yaw, vector col, float seat, vector pose, vector n, vector swing) HB_Player =
{
	local vector mn, mx, mid, side, fw;
	local float h, low, i;
	h = HB_Hull(duck);
	mn = hb_mn; mx = hb_mx;
	HB_Box(org + mn, org + mx, col);
	low = org_z + mn_z;
	mid = org + (mn + mx) * 0.5;
	makevectors([0, yaw, 0]);
	side = v_right;
	fw = v_forward;
	if (seat)
	{
		HB_Capsule([mid_x, mid_y, low + 44], 0, 9, '1 0.85 0.2');
		HB_Capsule([mid_x, mid_y, low + 10], 22, 10, '1 0.85 0.2');
		for (i = -1; i <= 1; i += 2)
		{
			HB_Capsule([mid_x, mid_y, low + 16] + side * (13 * i), 16, 5, '1 0.85 0.2');
			HB_Capsule([mid_x, mid_y, low + 2] + side * (9 * i) + fw * 4, 8, 7, '1 0.85 0.2');
		}
		return;
	}
	HP_Joints(pose, n, yaw, swing, h);
	HP_Place([org_x, org_y, low], yaw, pose_x);
	for (i = 0; i < HP_PIECES; i += 1)
	{
		HP_Piece(i);
		HB_Segment(hp_a, hp_b, hp_r, '1 0.85 0.2');
	}
};

// P2540: a drawn body's hit pose inputs, as the server steps them (sv_stick.qc Stick_PoseNow, Stick_SwingNow).
vector(entity e, float pitch) HB_PoseOf = { return e ? [e.rm_air, e.rm_carve, pitch] : '1 0 0'; };
vector(entity e) HB_SwingOf =
{
	local float age;
	if (!e || !Stick_IsWeapon(e.rm_held)) return '0 0 0';
	age = (e.qp_weapon == e.rm_held && e.qp_shotat) ? cltime - e.qp_shotat : 0;
	if (age < 0 || age >= STICK_SWING) age = 0;
	return [e.rm_held, age, e.rm_alt];
};

void() HB_Draw3D =
{
	local float i, k, j, f, age, me, side, near, far;
	local entity e, b;
	local vector c, p, col, u, v, d;
	if (!hb_on) return;
	hb_cam = getproperty(VF_ORIGIN);
	me = player_localnum;
	for (i = 0; i < QP_NET_SLOTS; i += 1)
	{
		if (!strlen(getplayerkeyvalue(i, "name"))) continue;
		if (btl_on) if (Battle_OutOf(i)) continue;
		if (i == me && !hud_external_view) continue;        // yours is round the camera
		if (i == me)
		{	// P2526: yours in third person is the predicted one (your pose-stream body is never drawn)
			if (btl_on) if (!Battle_TeamOf(me)) continue;
			d = getproperty(VF_CL_VIEWANGLES);
			HB_Player(pmove_org, Battle_MeDucked(), d_y,
			          btl_on ? Battle_Ink(Battle_TeamOf(me)) : '0.9 0.9 0.9', Battle_DizzyLeft(me) > 0.15 && pmove_onground,
			          HB_PoseOf(qp_self, d_x), qp_self ? qp_self.rm_plane : '0 0 0', HB_SwingOf(qp_self));
			continue;
		}
		e = Body_Find(i);
		if (!e) continue;
		col = btl_on ? Battle_Ink(Battle_TeamOf(i)) : '0.9 0.9 0.9';
		HB_Player(e.pb_rorg, (e.pb_rfl & PBF_DUCKED) != 0, e.pb_rang_y, col, e.btl_sit > 0.5,
		          HB_PoseOf(e, e.pb_rang_x), e.rm_plane, HB_SwingOf(e));
	}
	for (k = 0; k < HB_SWEEPS; k += 1)
	{	// the server's sweeps, fading over 2.5 s (yours in first person 1 s: it is all round the camera)
		age = time - hb_sat[k];
		side = (hb_sp[k] == me + 1 && !hud_external_view && !Spec_Active());
		if (!hb_sat[k] || age > (side ? 1 : 2.5) || age < 0) continue;
		col = (hb_shit[k] ? '1 0.2 0.15' : '0.2 0.9 1') * (1 - age / 3.5);
		f = vlen(hb_st[k] - hb_sg[k]);
		if (!hb_shit[k])
		{	// the slab between this shaft and the one before it, as thick as the body tests read it (Stick_Reach)
			j = hb_sl[k];
			if (j < 0) { HB_Line(hb_sg[k], hb_st[k], col); continue; }
			if (hb_sp[j] != hb_sp[k] || hb_sat[k] - hb_sat[j] > 0.5 || hb_sat[k] < hb_sat[j]) continue;       // the ring lapped it
			near = Stick_Reach(hb_sw[k], 0, f + STICK_HAND);
			far = Stick_Reach(hb_sw[k], f, f + STICK_HAND);
			u = hb_sn[k];
			v = (hb_sl[j] >= 0) ? hb_sn[j] : u;
			d = hb_st[k] + normalize(hb_st[k] - hb_sg[k]) * (far * 0.5);
			p = hb_st[j] + normalize(hb_st[j] - hb_sg[j]) * (far * 0.5);
			age = 0.3 * (1 - age / (side ? 1 : 2.5));
			HB_Face(hb_sg[j] + v * near, p + v * far, d + u * far, hb_sg[k] + u * near, col, age);
			HB_Face(hb_sg[j] - v * near, p - v * far, d - u * far, hb_sg[k] - u * near, col, age);
			HB_Line(p + v * far, d + u * far, col);
			HB_Line(p - v * far, d - u * far, col);
			HB_Line(hb_sg[j], hb_sg[k], col * 0.7);
			if (hb_pi[hb_sp[k]] == k) HB_Line(hb_sg[k], hb_st[k], col);         // where it stopped
			continue;
		}
		HB_Line(hb_sg[k], hb_st[k], col);
		if (side) { if (hb_shit[k]) HB_Box(hb_sa[k] - '2 2 2', hb_sa[k] + '2 2 2', '1 0.1 0.1'); continue; }
		d = normalize(hb_st[k] - hb_sg[k]);
		u = normalize(crossproduct(d, hb_cam - hb_st[k]));
		if (vlen(u) < 0.5) u = '1 0 0';
		v = crossproduct(u, d);
		// its thickness as the body tests read it (Stick_Reach): the outline from the hands to the tip, and the tip's ring
		HB_Line(hb_sg[k] + u * Stick_Reach(hb_sw[k], 0, f + STICK_HAND), hb_st[k] + u * Stick_Reach(hb_sw[k], f, f + STICK_HAND), col * 0.7);
		HB_Line(hb_sg[k] - u * Stick_Reach(hb_sw[k], 0, f + STICK_HAND), hb_st[k] - u * Stick_Reach(hb_sw[k], f, f + STICK_HAND), col * 0.7);
		HB_Circle(hb_st[k], u, v, Stick_Reach(hb_sw[k], f, f + STICK_HAND), col, 8);
		if (hb_shit[k]) HB_Box(hb_sa[k] - '2 2 2', hb_sa[k] + '2 2 2', '1 0.1 0.1');
	}
	if (btl_on)
	for (b = find(world, classname, "btl_ball"); b; b = find(b, classname, "btl_ball"))
		if (b.btl_bst) { p = Battle_BallPos(b); HB_Box(p + BTL_BALL_MINS, p + BTL_BALL_MAXS, '1 1 0.6'); }
	if (btl_bomb) if (bomb_cur)
	{
		HB_Box(bomb_at - '7 7 7', bomb_at + '7 7 7', '1 0.55 0.1');
		side = Bomb_Hunts(bomb_cur);
		if (bomb_cur.bomb_st == BOMB_FLY)
		for (i = 0; i < QP_NET_SLOTS; i += 1)
		{	// where it reaches a hunted player: their box grown by 9
			if (!strlen(getplayerkeyvalue(i, "name")) || Battle_OutOf(i)) continue;
			if (side) if (Battle_TeamOf(i) != side) continue;
			e = Body_Find(i);
			if (!e) continue;
			HB_Hull((e.pb_rfl & PBF_DUCKED) != 0);      // sv_bomb.qc Bomb_Reached: the box grown by 9
			HB_Box(e.pb_rorg + hb_mn - '9 9 9', e.pb_rorg + hb_mx + '9 9 9', '1 0.15 0.1');
		}
		if (!Spec_Active()) if (!Battle_OutOf(me)) if (Battle_TeamOf(me))       // either side: the other may super-hit (P2494)
		{	// your reach, level with your chest, and its front half
			c = Bomb_Chest(me + 1);
			u = getproperty(VF_CL_VIEWANGLES);
			makevectors([0, u_y, 0]);
			HB_Circle(c, v_forward, v_right, btl_reach ? btl_reach : 100, '0.3 1 0.4', 32);
			HB_Line(c - v_right * (btl_reach ? btl_reach : 100), c + v_right * (btl_reach ? btl_reach : 100), '0.3 1 0.4');
		}
	}
	if (hb_vat && time - hb_vat < 3)
		HB_Line(hb_vc, hb_vw, (hb_vwhy == HB_SW_HIT) ? '0.3 1 0.4' : '1 0.6 0.35');
};

string(float why) HB_Why =
{
	if (why == HB_SW_HIT) return "HIT";
	if (why == HB_SW_FAR) return "out of reach";
	if (why == HB_SW_BEHIND) return "behind you at the click";
	if (why == HB_SW_WALL) return "a wall between";
	if (why == HB_SW_SIDE) return "not your side's to hit";
	if (why == HB_SW_COOL) return "in the cooldown after a miss";
	if (why == HB_SW_LATE) return "clicked after it landed";
	if (why == HB_SW_OWN) return "the swing that sent it";
	if (why == HB_SW_USED) return "its super hit is spent this turn";
	return "?";
};

// One legend line above the bottom hints, and the last swing at the bomb's verdict over it.
void(vector scr) HB_Hud =
{
	local float px, y, sc, x, w;
	local string s;
	if (!hb_on) return;
	sc = bound(1, ui_cv_scale, 2);
	Font_Set(ui_font_ui);
	px = Font_Px(12 * sc);
	y = scr_y - px * 6.5;
	s = "HITBOXES   box   bat capsules   bat sweep (hit)   bomb / ball   reached in   your reach";     // the pieces below, measured
	w = stringwidth(s, TRUE, [px, px]);
	x = (scr_x - w) * 0.5;
	drawfill([x - px * 0.5, y - px * 0.3], [w + px, px * 1.6], '0 0 0', 0.55, 0);
	HUD_Text([x, y], "HITBOXES  ", px, '1 1 1', 1); x += stringwidth("HITBOXES  ", TRUE, [px, px]);
	HUD_Text([x, y], " box  ", px, '0.9 0.9 0.9', 1); x += stringwidth(" box  ", TRUE, [px, px]);
	HUD_Text([x, y], " bat capsules  ", px, '1 0.85 0.2', 1); x += stringwidth(" bat capsules  ", TRUE, [px, px]);
	HUD_Text([x, y], " bat sweep ", px, '0.2 0.9 1', 1); x += stringwidth(" bat sweep ", TRUE, [px, px]);
	HUD_Text([x, y], "(hit)  ", px, '1 0.25 0.2', 1); x += stringwidth("(hit)  ", TRUE, [px, px]);
	HUD_Text([x, y], " bomb ", px, '1 0.55 0.1', 1); x += stringwidth(" bomb ", TRUE, [px, px]);
	HUD_Text([x, y], "/ ball  ", px, '1 1 0.6', 1); x += stringwidth("/ ball  ", TRUE, [px, px]);
	HUD_Text([x, y], " reached in  ", px, '1 0.15 0.1', 1); x += stringwidth(" reached in  ", TRUE, [px, px]);
	HUD_Text([x, y], " your reach", px, '0.3 1 0.4', 1);
	if (hb_vat && time - hb_vat < 6)
		HUD_TextC([scr_x * 0.5, y - px * 1.7], sprintf("last swing at the bomb: %s, %g away (reach %g)", HB_Why(hb_vwhy), hb_vd, hb_vreach),
		          px, (hb_vwhy == HB_SW_HIT) ? '0.3 1 0.4' : '1 0.6 0.35', 1);
	Font_Reset();
};
