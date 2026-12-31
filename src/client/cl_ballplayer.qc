// P2705 (Lex, 25 Dec, for a tutorial video): cl_ragdoll_player 3 draws every player, live or in a demo, as a light blue
// ball with a red arrow along the velocity. The arrow also hangs in the first-person view (cl_ball_arrow 0: not there).
// This client's view only. Off in Battle and Bomb Surf: there the body's pose, side and bat are part of the game.
#define BALL_MODEL "models/ftesurf/ball.iqm"            // tools/ball_model.py: radius 1
#define BALL_ARROWMODEL "models/ftesurf/ball_arrow.iqm" // length 1 along +X, its head painted last
#define BALL_ARROWTAIL "models/ftesurf/ball_arrow_tail.iqm"     // the same, its shaft last
#define BALL_NECK 0.68          // where the head starts
#define BALL_REACH 2.6          // the arrow's length from the centre, in radii
#define BALL_MINSPEED 30        // u/s: no arrow below it
entity ball_ent, ball_arrowent, ball_arrowtail;
float ball_tried;
// Radius = half the hull's height. A standing hull and this ball then touch the floor together, and a 40 to 60 degree
// ramp within a few units of each other (3 on ramps square to the map, 3.6 on a diagonal 53 degree one); a duck in the air moves neither centre.
float ball_stand, ball_duck;
.vector ball_prev, ball_vel;
.float ball_prevt;

void() Ball_Refresh =           // QP_Refresh, before it reads qp_house
{
	local float want, h;
	want = (cvar("cl_ragdoll_player") == 3 && !btl_on);
	if (want && !ball_tried)
	{
		ball_tried = TRUE;
		if (QP_Exists(BALL_MODEL) && QP_Exists(BALL_ARROWMODEL) && QP_Exists(BALL_ARROWTAIL))
		{
			precache_model(BALL_MODEL);
			precache_model(BALL_ARROWMODEL);
			precache_model(BALL_ARROWTAIL);
			ball_ent = spawn();
			setmodel(ball_ent, BALL_MODEL);
			ball_arrowent = spawn();
			setmodel(ball_arrowent, BALL_ARROWMODEL);
			ball_arrowtail = spawn();
			setmodel(ball_arrowtail, BALL_ARROWTAIL);
			ball_ent.effects = EF_FULLBRIGHT;
		}
		else print("Ball player model: its files are missing; using Ragdoll Man.\n");
	}
	if (!ball_ent) want = FALSE;
	if (want != ball_on)
	{
		ball_on = want;
		QP_FreeDoll("model change", FALSE);
		qp_wallat = qf_ok = 0;
		if (qp_self) qp_self.qp_dtbase = 0;
	}
	if (!ball_on) return;
	h = qp_centered ? 72 : serverkeyfloat("pm_standheight");
	ball_stand = (h > 0 ? h : 62) * 0.5;
	h = qp_centered ? 36 : serverkeyfloat("pm_duckheight");
	ball_duck = (h > 0 ? h : 45) * 0.5;
};

// The arrow, len long from tail. RF_USEAXIS takes its size from the axes. ontop: no depth test, so neither its own ball
// nor the ramp it is about to board hides it; the part nearer the eye is then painted last.
void(vector tail, vector vel, float len, float flags, float ontop) Ball_Arrow =
{
	local vector sf, sr, su, eye;
	local entity e;
	if (vlen(vel) < BALL_MINSPEED) return;
	sf = v_forward; sr = v_right; su = v_up;
	v_forward = normalize(vel);
	eye = getproperty(VF_ORIGIN);
	e = ((eye - tail) * v_forward > len * BALL_NECK) ? ball_arrowent : ball_arrowtail;
	e.effects = EF_FULLBRIGHT | (ontop ? EF_NODEPTHTEST : 0);
	v_right = crossproduct(v_forward, '0 0 1');
	v_right = (vlen(v_right) < 0.001) ? '0 -1 0' : normalize(v_right);
	v_up = crossproduct(v_right, v_forward) * len;
	v_forward *= len;
	v_right *= len;
	setorigin(e, tail);
	e.renderflags = RF_USEAXIS | RF_NOSHADOW | flags;
	addentity(e);
	v_forward = sf; v_right = sr; v_up = su;
};

// The pose stream sends a velocity only to a spectator: otherwise from the drawn path, eased over 30 ms.
vector(entity e, vector centre, float cut) Ball_PathVel =
{
	local float dt;
	dt = cltime - e.ball_prevt;
	if (dt == 0) return e.ball_vel;
	if (cut || !e.ball_prevt || dt < 0 || dt > 0.25 || vlen(centre - e.ball_prev) > max(64, 6500 * dt))
		e.ball_vel = '0 0 0';
	else
		e.ball_vel += ((centre - e.ball_prev) * (1 / dt) - e.ball_vel) * min(1, dt / 0.03);
	e.ball_prev = centre;
	e.ball_prevt = cltime;
	return e.ball_vel;
};

vector(vector feet, float ducked) Ball_Centre = { return feet + [0, 0, ducked ? ball_duck : ball_stand]; };

// slot: 1-based, for a body part way through a portal; 0 for a recording's runner.
void(vector feet, float ducked, vector vel, float flags, float slot) Ball_Add =
{
	local float r;
	local vector eye;
	r = ducked ? ball_duck : ball_stand;
	ball_ent.scale = r;
	ball_ent.renderflags = flags;
	setorigin(ball_ent, Ball_Centre(feet, ducked));
	if (slot) PG_AddBody(ball_ent, ball_ent, slot);
	else addentity(ball_ent);
	eye = getproperty(VF_ORIGIN);
	traceline(eye, ball_ent.origin, MOVE_NOMONSTERS, world);     // not through a wall from another player
	Ball_Arrow(ball_ent.origin, vel, r * BALL_REACH, flags, trace_fraction == 1);
};

// A save-lock hold zeroes the live velocity; the arrow shows the one you will leave with.
vector() Ball_LiveVel =
{
	if (getstatf(STAT_FS_HOLD)) return HUD_LiveVel();
	return pmove_vel;
};

void(vector feet, float ducked) Ball_Self =
{
	qp_self.rm_held = qp_self.rm_tail = 0;      // no gun or bat at its side
	qp_wallat = qf_ok = 0;                      // nor a crash body
	Ball_Add(feet, ducked, Ball_LiveVel(), RF_EXTERNALMODEL, player_localnum + 1);
};

// Body_Predraw, once the body is placed and known to be shown.
void(entity b, vector feet, float ducked) Ball_Body =
{
	local vector vel;
	vel = Ball_PathVel(b, Ball_Centre(feet, ducked), b.pb_snap || (b.pb_rfl & PBF_HELD));
	if (b.pb_rfl & PC_SPEC) vel = b.pb_rvel;
	Ball_Add(feet, ducked, vel, 0, b.pb_slot);
};

// First person, live, spectating or in a demo: under the speed readout, 14 u ahead of the eye and as large at any field
// of view. Inside the hull no wall can cover it, and unlike the viewmodel's depth range it keeps the view's own
// projection, so it points true.
void(float liveview) Ball_ViewArrow =
{
	local vector vel, ang, size, c;
	local float t, mode;
	if (!ball_on || !cvar("cl_ball_arrow") || hud_external_view || rw_on) return;
	if (rec_wt_on)
	{
		if (wt_cam_mode != WT_CAM_EYES) return;
		vel = rec_wt_vel;
	}
	else if (spc_hud)
	{
		if (spc_mode != SPM_FIRST) return;
		vel = spc_hvel;
	}
	else if (liveview) vel = Ball_LiveVel();
	else return;
	// the view's half height at distance 1 (Body_PoseDue)
	size = getproperty(VF_SIZE);
	ang = getproperty(VF_FOV);
	t = ang_y;
	if (t <= 0) t = getproperty(VF_AFOV);
	if (t <= 0) t = cvar("fov");
	t = bound(10, t, 170) * (0.5 * 3.141593 / 180);
	t = sin(t) / cos(t);
	if (ang_y <= 0)
	{	// scr_fov_mode: 4 (the default) a 4:3 view's width, 0 and 2 the width, 1 and 3 the height
		mode = cvar("scr_fov_mode");
		if (mode == 4) t *= 0.75;
		else if (mode != 1 && mode != 3) t *= size_y / max(1, size_x);
	}
	ang = getproperty(VF_ANGLES);
	makevectors(ang);
	c = getproperty(VF_ORIGIN) + v_forward * 14 - v_up * (14 * t * 0.68);
	Ball_Arrow(c - normalize(vel) * (3.4 * t), vel, 6.8 * t, RF_FIRSTPERSON, FALSE);
};
