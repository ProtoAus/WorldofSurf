/*
  cl_monitor.qc -- func_monitor screens (P2560, Lex: greatriver's decorations drawn).

  A func_monitor's faces carry a material whose base texture is _rt_Camera, which the hl2 plugin draws from the
  render target `base` (mat_vmt.c, vmt/rt). Source renders the monitor's point_camera into it while the monitor is
  in view, one camera at a time. Here: the camera a monitor names (its `target`, else an info_camera_link that
  names the monitor), at 256 x 256 and at most 15 times a second, for the nearest monitor within MON_DIST that is
  in front of the view and in its PVS. The picture is a frame behind (drawn after the main view, as Battle_Inset).
  vbsp_monitors 0 turns it off.
*/
#define MON_MAX 8
#define MON_DIST 1536
#define MON_PX 256
float mon_n;
entity mon_ent[MON_MAX];        // a monitor's centre, linked for Scene_InPVS
vector mon_corg[MON_MAX], mon_cang[MON_MAX];
float mon_cfov[MON_MAX];
float mon_next, mon_dbgat;

void() Monitor_LoadForMap =
{
	local string tok, key, cn, tname, target, cam, model;
	local vector org, ang;
	local float fov, i, j;
	local strbuf cams, mons, links;
	for (i = 0; i < mon_n; i += 1) if (mon_ent[i]) remove(mon_ent[i]);
	mon_n = 0;
	registercvar("vbsp_monitors", "1");
	// cameras "name\torigin\tangles\tfov"; monitors "name\ttarget\torigin"; links "monitor\tcamera"
	cams = buf_create(); mons = buf_create(); links = buf_create();
	Lump_Walk("", "point_camera func_monitor info_camera_link");
	while ((tok = getentitytoken()) != "")
	{
		if (tok != "{") continue;
		cn = tname = target = cam = model = "";
		org = ang = '0 0 0';
		fov = 90;
		while ((key = getentitytoken()) != "" && key != "}")
		{
			tok = getentitytoken();
			key = strtolower(key);
			if (key == "classname") cn = tok;
			else if (key == "targetname") tname = strtolower(tok);
			else if (key == "target") target = strtolower(tok);
			else if (key == "pointcamera") cam = strtolower(tok);
			else if (key == "origin") org = stov(tok);
			else if (key == "angles") ang = stov(tok);
			else if (key == "fov") fov = stof(tok);
		}
		if (cn == "point_camera") bufstr_add(cams, sprintf("%s\t%v\t%v\t%g", tname, org, ang, fov), TRUE);
		else if (cn == "func_monitor") bufstr_add(mons, sprintf("%s\t%s\t%v", tname, target, org), TRUE);
		else if (cn == "info_camera_link") bufstr_add(links, sprintf("%s\t%s", target, cam), TRUE);
	}
	for (i = 0; i < buf_getsize(mons) && mon_n < MON_MAX; i += 1)
	{
		tokenizebyseparator(bufstr_get(mons, i), "\t");
		tname = argv(0); cam = argv(1); org = stov(argv(2));
		if (org == '0 0 0') continue;          // no origin key: no place to gate it by
		for (j = 0; j < buf_getsize(links); j += 1)
		{
			tokenizebyseparator(bufstr_get(links, j), "\t");
			if (tname != "") if (argv(0) == tname) cam = argv(1);
		}
		for (j = 0; j < buf_getsize(cams); j += 1)
		{
			tokenizebyseparator(bufstr_get(cams, j), "\t");
			if (argv(0) != cam) continue;
			mon_corg[mon_n] = stov(argv(1));
			mon_cang[mon_n] = stov(argv(2));
			mon_cfov[mon_n] = bound(10, stof(argv(3)), 150);
			mon_ent[mon_n] = spawn();
			setorigin(mon_ent[mon_n], org);
			setsize(mon_ent[mon_n], '-16 -16 -16', '16 16 16');
			mon_n += 1;
			break;
		}
	}
	buf_del(cams); buf_del(mons); buf_del(links);
	if (mon_n) dprint(sprintf("monitors: %g with a camera\n", mon_n));
};

void() Monitor_Frame =
{
	local float i, best, bd, d, mind, maxd, persp, dw, dc, ds;
	local vector eye, fwd, vmin, vsz, org, ang, fov;
	if (!mon_n || !cvar("vbsp_monitors") || time < mon_next) return;
	eye = getproperty(VF_ORIGIN);
	makevectors(getproperty(VF_ANGLES));
	fwd = v_forward;
	best = -1; bd = MON_DIST;
	for (i = 0; i < mon_n; i += 1)
	{
		d = vlen(mon_ent[i].origin - eye);
		if (d >= bd) continue;
		if ((mon_ent[i].origin - eye) * fwd < -32) continue;
		if (!Scene_InPVS(mon_ent[i], FALSE)) continue;
		best = i; bd = d;
	}
	if (cvar("developer") >= 2) if (time >= mon_dbgat) { mon_dbgat = time + 1; print(sprintf("monitor: nearest %g of %g (%.0f away)\n", best, mon_n, bd)); }
	if (best < 0) return;
	mon_next = time + 1 / 15;
	vmin = getproperty(VF_MIN); vsz = getproperty(VF_SIZE); fov = getproperty(VF_FOV);
	org = getproperty(VF_ORIGIN); ang = getproperty(VF_ANGLES);
	mind = getproperty(VF_MINDIST); maxd = getproperty(VF_MAXDIST); persp = getproperty(VF_PERSPECTIVE);
	dw = getproperty(VF_DRAWWORLD); dc = getproperty(VF_DRAWCROSSHAIR); ds = getproperty(VF_DRAWENGINESBAR);
	setproperty(VF_RT_DESTCOLOUR, "base", 1, [MON_PX, MON_PX]);
	clearscene();
	setproperty(VF_MIN, '0 0 0');
	setproperty(VF_SIZE, [MON_PX, MON_PX]);
	setproperty(VF_AFOV, mon_cfov[best]);
	setproperty(VF_ORIGIN, mon_corg[best]);
	setproperty(VF_ANGLES, mon_cang[best]);
	setproperty(VF_DRAWWORLD, 1);
	setproperty(VF_DRAWCROSSHAIR, 0);
	setproperty(VF_DRAWENGINESBAR, 0);
	addentities(MASK_ENGINE);
	renderscene();
	setproperty(VF_MIN, vmin); setproperty(VF_SIZE, vsz); setproperty(VF_FOV, fov);
	setproperty(VF_ORIGIN, org); setproperty(VF_ANGLES, ang);
	setproperty(VF_MINDIST, mind); setproperty(VF_MAXDIST, maxd); setproperty(VF_PERSPECTIVE, persp);
	setproperty(VF_DRAWWORLD, dw); setproperty(VF_DRAWCROSSHAIR, dc); setproperty(VF_DRAWENGINESBAR, ds);
	setproperty(VF_RT_DESTCOLOUR, "");
};
