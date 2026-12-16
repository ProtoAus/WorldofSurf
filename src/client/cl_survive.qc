// Survival ragdoll (branch ragdoll-survival): a crashed robot panics while falling, holds on to a ledge in reach,
// pulls up and climbs over; after landing he gets up and strikes robot poses. Client-only and cosmetic, off by default (cl_ragdoll_survive). Bodies are steered with
// impulsebody like RM_Reach, so no engine change: "strength" here is a cap on how fast a body is pushed.
// Runs from RM_Reflex (one sample per 0.05 s, the default r_ragdoll_rate 20). Units are game units.
.float rs_state, rs_at, rs_held, rs_cool, rs_top, rs_fall, rs_slow, rs_gz;
.float rs_lookdbg, rs_turndbg;
.vector rs_grip_l, rs_grip_r, rs_n, rs_edge, rs_base, rs_face, rs_neck, rs_h;
float rs_flat_ready;
.float rs_wave, rs_fear, rs_mood, rs_relief, rs_bob, rs_said;
#define RS_FLY 0
#define RS_HANG 1
#define RS_CLIMB 2
#define RS_POSE 3
#define RS_DONE 4
#define RS_STAND 5
#define RS_IDLE 6
#define RS_DYING 7

void(entity body, string name, vector v) RS_Push =
{
	skel_ragupdate(body, sprintf("impulsebody %s %g %g %g", name, v_x, v_y, v_z), 0);
};

// Same, with an angular rate (world rad/s, pr_skelobj.c's impulsebody).
void(entity body, string name, vector v, vector w) RS_PushW =
{
	skel_ragupdate(body, sprintf("impulsebody %s %g %g %g %g %g %g", name, v_x, v_y, v_z, w_x, w_y, w_z), 0);
};

// Angular rate that turns a bone's forward axis toward dir, capped at cap rad/s.
.vector rs_lean;
vector(entity body, string bone, vector dir, float k, float cap) RS_Aim =
{
	local vector w;
	QP_Tag(body, gettagindex(body, bone));
	w = crossproduct(v_forward, normalize(dir)) * k;
	if (vlen(w) > cap) w = normalize(w) * cap;
	return w;
};

// Eyes (cl_ragman.qc: skin = paint + 0 normal, + RM_ZAP, + RM_OUT). The crash sets OUT; he comes back online.
// The moods are skins 15+ (after the lid and blink), from tools/ragman.py's FACES.
#define RS_SCARED 15
#define RS_TERRIFIED 18
#define RS_STRAIN 21
#define RS_DIZZY 24
#define RS_RELIEVED 27
#define RS_HAPPY 30
void(entity body, float eyes) RS_Eyes =
{
	local float paint;
	if (!rm_eyes) return;
	paint = body.skin;
	while (paint >= RM_ZAP) paint -= RM_ZAP;
	body.skin = paint + eyes;
};

string RS_BONES[17] = {"Hip", "UpperLeg_L", "LowerLeg_L", "Foot_L", "UpperLeg_R", "LowerLeg_R", "Foot_R", "Spine1", "Spine2",
	"Neck", "Head", "UpperArm_L", "LowerArm_L", "Hand_L", "UpperArm_R", "LowerArm_R", "Hand_R"};

// Limbs left. QC's ! binds looser than +, hence the parentheses.
float(entity body) RS_Legs = { return (!(body.rm_broken & RM_LEFT_LEG)) + (!(body.rm_broken & RM_RIGHT_LEG)); };
float(entity body) RS_Arms = { return (!(body.rm_broken & RM_LEFT_ARM)) + (!(body.rm_broken & RM_RIGHT_ARM)); };

// Velocity that moves `from` to `to`, gain k per second, capped at `cap` u/s.
vector(vector from, vector to, float k, float cap) RS_Seek =
{
	local vector v;
	v = (to - from) * k;
	if (vlen(v) > cap) v = normalize(v) * cap;
	return v;
};

// A wall face near the shoulders (along the travel, then all round) whose walkable top is within reach.
// Sets rs_edge (on the face line, at the top), rs_n (outward, horizontal) and rs_top.
// hud_joke_debug 2: why each search failed, summed per crash and printed when he lands (RS_TryStand).
.float rs_nfast, rs_nramp, rs_nwall, rs_ntop, rs_nreach, rs_nstep;
float(entity body, vector sh, vector vel) RS_FindEdge =
{
	local vector d, from, hitp, hitn, rim;
	local float i, h, best, len, s, ramp;
	s = body.scale;
	len = best = 72 * s;   // tuning (2026-12-16): overboard first, was 44
	hitp = hitn = '0 0 0';
	ramp = FALSE;
	for (i = -1; i < 8; i += 1)
	{
		if (i < 0)
		{
			d = vel;
			d_z = 0;
			if (d * d < 40 * 40) continue;
			d = normalize(d);
		}
		else d = [cos(i * 0.785398), sin(i * 0.785398), 0];
		for (h = 0; h < 5; h += 1)
		{
			from = sh + '0 0 1' * ((h == 4 ? 34 : h == 0 ? 14 : h == 1 ? 0 : h == 2 ? -16 : -32) * s);
			traceline(from, from + d * len, MOVE_NOMONSTERS, world);
			if (!trace_startsolid && trace_fraction < 1 && trace_plane_normal_z > 0.5 && trace_plane_normal_z < 0.7) ramp = TRUE;
			if (trace_startsolid || trace_fraction >= 1 || fabs(trace_plane_normal_z) > 0.5) continue;
			if (trace_fraction * len < best)
			{
				best = trace_fraction * len;
				hitp = trace_endpos;
				hitn = trace_plane_normal;
			}
		}
	}
	if (best >= len) { if (ramp) body.rs_nramp += 1; else body.rs_nwall += 1; return FALSE; }
	hitn_z = 0;
	hitn = normalize(hitn);
	rim = hitp - hitn * 3;
	traceline([rim_x, rim_y, sh_z + 70 * s], [rim_x, rim_y, sh_z - 56 * s], MOVE_NOMONSTERS, world);
	if (trace_startsolid || trace_fraction >= 1 || trace_plane_normal_z < 0.7) { body.rs_ntop += 1; return FALSE; }
	if (trace_endpos_z > sh_z + 60 * s || trace_endpos_z < sh_z - 48 * s) { body.rs_nreach += 1; return FALSE; }   // was +28 / -36
	rim = trace_endpos + hitn * 3;
	// A step is not a ledge: there must be no ground within 24 u below the top, just outside the face.
	traceline(rim + hitn * (6 * s) - '0 0 2', rim + hitn * (6 * s) - '0 0 1' * (26 * s), MOVE_NOMONSTERS, world);
	if (trace_startsolid || trace_fraction < 1) { body.rs_nstep += 1; return FALSE; }
	body.rs_top = rim_z;
	body.rs_n = hitn;
	body.rs_edge = rim;
	return TRUE;
};

// Where a hand holds: opposite its shoulder along the edge, at most 12 u from the found point.
vector(entity body, vector shoulder) RS_Spot =
{
	local vector along;
	local float k;
	along = normalize(crossproduct('0 0 1', body.rs_n));
	k = bound(-12 * body.scale, (shoulder - body.rs_edge) * along, 12 * body.scale);
	return body.rs_edge + along * k + body.rs_n * 2 + '0 0 2';
};

void(entity body, float arm, vector grip) RS_Hold =
{
	local float left;
	local vector hand;
	left = arm == RM_LEFT_ARM;
	hand = QP_Tag(body, gettagindex(body, left ? "Hand_L" : "Hand_R"));
	if (vlen(grip - hand) > 30 * body.scale)   // was 14
	{
		body.rs_held = body.rs_held - (body.rs_held & arm);
		body.rs_cool = cltime + 0.4;
		if (cvar("hud_joke_debug") >= 2) print(sprintf("survive: %s hand slipped\n", left ? "left" : "right"));
		return;
	}
	// Static handhold: the hand is pulled back onto it every sample, whatever the joints did meanwhile.
	RS_Push(body, left ? "lforearm" : "rforearm", RS_Seek(hand, grip, 30, 800));   // was 18, 320
};

// About to hit something, a bracing mode chosen by rule:
// ground while upright -> feet first; a wall -> arms out with bent elbows, head back; otherwise curl up.
.float rs_brace;
void(entity body, vector vel, vector n) RS_Brace =
{
	local vector chest, fwd, upv, side, sh, hand, hip, knee, neck, goal;
	local float i, mode, s;
	s = body.scale;
	chest = QP_Tag(body, qp_chest);
	fwd = v_forward;
	upv = v_up;
	side = v_right;
	neck = QP_Tag(body, gettagindex(body, "Neck"));
	RS_Eyes(body, RS_TERRIFIED);
	mode = 3;                                   // curl up
	if (fabs(n_z) < 0.7) mode = 2;              // wall
	else if (n_z > 0 && upv_z > 0.5) mode = 1;  // feet first
	if (mode == 1 && !RS_Legs(body)) mode = 4;  // no legs: land on the hands
	if (mode == 2 && !RS_Arms(body)) mode = 5;  // no arms: feet to the wall
	if (mode != body.rs_brace)
	{
		body.rs_brace = mode;
		if (cvar("hud_joke_debug") >= 2)
			print(mode == 1 ? "survive: landing feet first\n" : mode == 2 ? "survive: bracing against the wall\n" :
				mode == 4 ? "survive: no legs, landing on his hands\n" : mode == 5 ? "survive: no arms, feet to the wall\n" : "survive: curling up\n");
	}
	for (i = 0; i < 2; i += 1)
	{
		if (!(body.rm_broken & (i ? RM_RIGHT_ARM : RM_LEFT_ARM)))
		{
			sh = QP_Tag(body, gettagindex(body, i ? "UpperArm_R" : "UpperArm_L"));
			hand = QP_Tag(body, gettagindex(body, i ? "Hand_R" : "Hand_L"));
			if (mode == 1) goal = sh + side * ((i ? 14 : -14) * s) + '0 0 2' * s;
			else if (mode == 2 || mode == 4) goal = sh - n * (16 * s);   // short of full reach: elbows stay bent
			else goal = neck + fwd * (8 * s) + upv * (3 * s) + side * ((i ? 4 : -4) * s);
			RS_Push(body, i ? "rforearm" : "lforearm", vel + RS_Seek(hand, goal, 11, 260));
		}
		if (!(body.rm_broken & (i ? RM_RIGHT_LEG : RM_LEFT_LEG)))
		{
			hip = QP_Tag(body, gettagindex(body, i ? "UpperLeg_R" : "UpperLeg_L"));
			knee = QP_Tag(body, gettagindex(body, i ? "LowerLeg_R" : "LowerLeg_L"));
			if (mode == 1) { goal = fwd; goal_z = 0; goal = hip - '0 0 12' * s + goal * (5 * s); }
			else if (mode == 2) goal = hip - upv * (8 * s) + fwd * (7 * s);
			else if (mode == 5) goal = hip - n * (12 * s);
			else goal = chest + fwd * (10 * s) - upv * (8 * s);
			RS_Push(body, i ? "rshin" : "lshin", vel + RS_Seek(knee, goal, 9, 240));
		}
	}
	if (mode == 2) RS_Push(body, "helmet", vel + RS_Seek(neck, neck + n * (6 * s), 6, 120));
};

// Falling with nothing close: windmill the arms out of phase and kick the legs. Hands off (FALSE) once a
// surface is under 0.3 s away, so RM_Brace still braces the landing.
// His voice, picked once per robot (each crash spawns a new doll): scream 1 (smooth, 392 Hz) or 2 (smooth siren,
// 523 Hz) from tools/ragman_fx.py, at 92-108%. rs_lift is the scream's last rise near the floor; the ow keeps it.
.float rs_voice, rs_take, rs_lift;
void(entity body) RS_Voice =
{
	if (body.rs_voice) return;
	body.rs_voice = 92 + random() * 16;
	body.rs_take = 1 + (random() < 0.5);
};

// Panicked fall: his scream. soundupdate starts it, follows the body and raises the pitch up to 20% as the floor
// (within 768 u) nears. RS_Survive stops it 0.12 s after the last call.
.float rs_scream, rs_scream_at, rs_scream_next;
float rs_scream_ready;
void(entity body, vector chest) RS_Scream =
{
	if (!body.rs_scream && cltime < body.rs_scream_next) return;
	if (!rs_scream_ready) { precache_sound("ragman/scream1.wav"); precache_sound("ragman/scream2.wav"); rs_scream_ready = TRUE; }
	RS_Voice(body);
	traceline(chest, chest - '0 0 768', MOVE_NOMONSTERS, world);
	body.rs_lift = 1 + 0.2 * (1 - trace_fraction);
	soundupdate(body, CHAN_VOICE, body.rs_scream ? "" : sprintf("ragman/scream%g.wav", body.rs_take),
		bound(0, cvar("cl_ragdoll_impact_volume"), 1) * 0.7, ATTN_NORM, body.rs_voice * body.rs_lift, 0, 0);
	body.rs_scream = TRUE;
	body.rs_scream_at = cltime;
};

// "Ow" on each new hit (RM_Impact moves rm_next_hit; it only fires at 90 u/s or more into a surface), at most
// every 0.5 s, in his voice. It takes the scream's channel, so a fall ends "aaah-OW", and the scream may come
// back once the ow is over (0.3 s).
.float rs_hit_seen, rs_ow_next;
float rs_ow_ready;
void(entity body) RS_Ow =
{
	local float p;
	if (body.rm_next_hit == body.rs_hit_seen) return;
	body.rs_hit_seen = body.rm_next_hit;
	if (cltime < body.rs_ow_next) return;
	body.rs_ow_next = cltime + 0.5;
	if (!rs_ow_ready) { precache_sound("ragman/ow1.wav"); precache_sound("ragman/ow2.wav"); precache_sound("ragman/ow3.wav"); rs_ow_ready = TRUE; }
	RS_Voice(body);
	if (!body.rs_scream) body.rs_lift = 1;
	p = body.rs_voice * body.rs_lift;
	if (body.rs_take == 2) p *= 523 / 392;   // the ow files are at scream 1's 392 Hz
	sound(body, CHAN_VOICE, sprintf("ragman/ow%g.wav", 1 + floor(random() * 2.999)), bound(0, cvar("cl_ragdoll_impact_volume"), 1) * 0.7,
		ATTN_NORM, p, 0);
	body.rs_scream = 0;
	body.rs_scream_next = cltime + 0.3;
};

float(entity body, vector vel) RS_Scared =
{
	local vector chest, fwd, upv, sh, hand, hip, knee;
	local float i, left, ph, s;
	chest = QP_Tag(body, qp_chest);
	if (vlen(vel) > 120)
	{
		traceline(chest, chest + vel * 0.35 + '0 0 -9', MOVE_NOMONSTERS, world);
		if (!trace_startsolid && trace_fraction < 1 && vel * trace_plane_normal < -45)
		{
			body.rs_fall = 0;
			if (body.rs_scream) body.rs_scream_at = cltime;   // still screaming as he braces
			RS_Brace(body, vel, trace_plane_normal);
			return TRUE;
		}
	}
	body.rs_brace = 0;
	if (vel_z > -120) { body.rs_fall = 0; return FALSE; }
	QP_Tag(body, qp_chest);
	RS_Eyes(body, body.rs_fear > 0.72 ? RS_TERRIFIED : RS_SCARED);
	RS_Scream(body, chest);
	fwd = v_forward;   // the chest's axes, from QP_Tag's gettaginfo
	upv = v_up;
	if (!body.rs_fall)
	{
		body.rs_fall = cltime;
		if (cvar("hud_joke_debug") >= 2) print(sprintf("survive: falling at %.0f u/s, panicking\n", vlen(vel)));
	}
	s = body.scale;
	ph = (cltime - body.rs_fall) * 15;   // about 2.4 turns a second
	for (i = 0; i < 2; i += 1)
	{
		left = i == 0;
		if (!(body.rm_broken & (left ? RM_LEFT_ARM : RM_RIGHT_ARM)))
		{
			sh = QP_Tag(body, gettagindex(body, left ? "UpperArm_L" : "UpperArm_R"));
			hand = QP_Tag(body, gettagindex(body, left ? "Hand_L" : "Hand_R"));
			RS_Push(body, left ? "lforearm" : "rforearm",
				vel + RS_Seek(hand, sh + (upv * cos(ph + i * 3.14159) + fwd * sin(ph + i * 3.14159)) * (20 * s), 11, 320));
		}
		if (!(body.rm_broken & (left ? RM_LEFT_LEG : RM_RIGHT_LEG)))
		{
			hip = QP_Tag(body, gettagindex(body, left ? "UpperLeg_L" : "UpperLeg_R"));
			knee = QP_Tag(body, gettagindex(body, left ? "LowerLeg_L" : "LowerLeg_R"));
			RS_Push(body, left ? "lshin" : "rshin",
				vel + RS_Seek(knee, hip - upv * (13 * s) + fwd * (sin(ph * 0.8 + i * 3.14159) * 9 * s), 9, 220));
		}
	}
	return TRUE;
};

// Steer one body: its bone toward base + side * y + up * z (z above the ground, from ragman.iqm's bind pose).
// lift scales the height (0 = on the ground, 1 = standing), never below 4 u.
void(entity body, string name, string bone, vector base, vector side, float y, float z, float lift, float cap) RS_Place =
{
	z = max(4, z * lift);
	RS_Push(body, name, RS_Seek(QP_Tag(body, gettagindex(body, bone)), base + side * (y * body.scale) + '0 0 1' * (z * body.scale), 6, cap));
};

// Hold him upright over his seat, ground at rs_gz. Every body is steered, or the joints hand the lift to the
// limp ones and gravity wins (the chest alone is 16 of 62 kg). Heights are ragman.iqm's bind pose, feet at 0.
// Missing limbs change the stance: one leg -> stand on it, centred, arms out for balance and a slight wobble;
// no legs -> sit up on the hips. Returns TRUE once he is up.
float(entity body, float cap, float lift) RS_Upright =
{
	local vector seat, base, side, fwd, tgt, v;
	local float s, legs, drop, ly, ry, ay, az, hi, lo, a;
	s = body.scale;
	legs = RS_Legs(body);
	seat = QP_Tag(body, qp_hip);
	QP_Tag(body, qp_chest);
	side = v_right;   // model +y is his left, so left limbs take -y here
	side_z = 0;
	side = normalize(side);
	if (body.rs_face != '0 0 0')
	{
		// Turn the stance to face rs_face, at most 0.35 rad a sample (7 rad/s at 20 Hz): the feet shuffle round.
		fwd = v_forward;
		fwd_z = 0;
		tgt = normalize([body.rs_face_y, -body.rs_face_x, 0]);   // right of the facing, as v_right is of v_forward
		if (side * [fwd_y, -fwd_x, 0] < 0) tgt = -tgt;
		a = bound(-0.35, atan2(side_x * tgt_y - side_y * tgt_x, side * tgt), 0.35);
		side = [cos(a) * side_x - sin(a) * side_y, sin(a) * side_x + cos(a) * side_y, 0];
		if (cvar("hud_joke_debug") >= 3 && cltime > body.rs_turndbg)
		{
			body.rs_turndbg = cltime + 0.5;
			print(sprintf("survive: turn, chest faces target %.2f, right agrees %.2f, step %.2f rad\n",
				normalize(fwd) * normalize([body.rs_face_x, body.rs_face_y, 0]), normalize(v_right - '0 0 1' * v_right_z) * [fwd_y, -fwd_x, 0] / vlen(fwd), a));
		}
	}
	base = body.rs_base;   // fixed when he started getting up: no gliding
	// Chest and head lead (pushing up on the arms), hips and legs follow.
	hi = min(1, lift * 1.6);
	lo = bound(0, (lift - 0.3) / 0.7, 1);
	drop = legs ? 0 : 25;   // sitting: everything above the hips comes down by the leg's height
	ly = -5;
	ry = 5;
	ay = 11.4;
	az = 38;
	if (legs == 1)
	{
		ly = ry = 0;   // the remaining leg goes under his centre
		ay = 18;       // elbows out for balance
		az = 45;
		base += side * (sin(cltime * 7) * 2 * s);
	}
	RS_Place(body, "seat", "Hip", base, side, 0, 32 - drop + body.rs_bob, lo, cap);
	if (body.rs_lean != '0 0 0')
	{
		v = QP_Tag(body, gettagindex(body, "Spine1"));
		RS_PushW(body, "chest", RS_Seek(v, base + '0 0 1' * (max(4, (36 - drop) * hi) * s), 6, cap), RS_Aim(body, "Spine2", body.rs_lean, 1.5, 2));
	}
	else RS_Place(body, "chest", "Spine1", base, side, 0, 36 - drop, hi, cap);
	RS_Place(body, "helmet", "Neck", base, side, 0, 55 - drop, hi, cap);
	body.rs_neck = base + '0 0 1' * (max(4, (55 - drop) * hi) * s);   // RS_Look holds the neck here
	if (!(body.rm_broken & RM_LEFT_LEG))
	{
		RS_Place(body, "lshin", "Foot_L", base, side, ly, 0, 1, cap);   // foot pressed to the ground: no tiptoes
		RS_Place(body, "lthigh", "UpperLeg_L", base, side, ly - 5 * (legs == 2), 31, lo, cap);
	}
	if (!(body.rm_broken & RM_RIGHT_LEG))
	{
		RS_Place(body, "rshin", "Foot_R", base, side, ry, 0, 1, cap);
		RS_Place(body, "rthigh", "UpperLeg_R", base, side, ry + 5 * (legs == 2), 31, lo, cap);
	}
	RS_Place(body, "larm", "UpperArm_L", base, side, -11.4, 49 - drop, hi, cap);
	RS_Place(body, "rarm", "UpperArm_R", base, side, 11.4, 49 - drop, hi, cap);
	if (!(body.rm_broken & RM_LEFT_ARM)) RS_Place(body, "lforearm", "LowerArm_L", base, side, -ay, az - drop, hi, cap);
	if (!(body.rm_broken & RM_RIGHT_ARM)) RS_Place(body, "rforearm", "LowerArm_R", base, side, ay, az - drop, hi, cap);
	base = QP_Tag(body, gettagindex(body, "Neck"));
	if (!legs) return base_z > body.rs_gz + 24 * s;
	return seat_z > body.rs_gz + 26 * s && base_z > body.rs_gz + 46 * s;
};

// Flat ground (under about 30 degrees) at most 8 u below p.
float(vector p) RS_Flat =
{
	traceline(p + '0 0 10', p - '0 0 8', MOVE_NOMONSTERS, world);
	return !trace_startsolid && trace_fraction < 1 && trace_plane_normal_z > 0.85;
};

// A foot on the ground: its bone within 7 u of the ground he stands on, and that ground flat.
float(entity body, string bone) RS_Planted =
{
	local vector f;
	f = QP_Tag(body, gettagindex(body, bone));
	return f_z < body.rs_gz + 7 * body.scale && RS_Flat(f);
};

// Feet on the ground (the seat when he has no legs), and still over the spot he got up on.
// Without that the lift is a free force, so he loses his footing instead.
float(entity body, float all) RS_Footing =
{
	local vector seat, d;
	local float n;
	seat = QP_Tag(body, qp_hip);
	d = seat - body.rs_base;
	d_z = 0;
	if (vlen(d) > 16 * body.scale) return FALSE;
	if (!RS_Legs(body)) return RS_Flat(seat);
	n = 0;
	if (!(body.rm_broken & RM_LEFT_LEG)) n += RS_Planted(body, "Foot_L");
	if (!(body.rm_broken & RM_RIGHT_LEG)) n += RS_Planted(body, "Foot_R");
	return all ? n == RS_Legs(body) : n > 0;
};

void(entity body, string why) RS_Fall =
{
	body.rs_state = RS_DONE;
	RS_Eyes(body, RM_OUT);
	if (cvar("hud_joke_debug") >= 2) print(sprintf("survive: %s\n", why));
};

// Turn the head to face a point. Looking up, RS_Upright also leans the chest back toward it (rs_lean);
// looking down never hunches him.
void(entity body, vector at, float k, float cap) RS_Look =
{
	local vector neck, d;
	neck = QP_Tag(body, gettagindex(body, "Neck"));
	d = at - QP_Tag(body, gettagindex(body, "Head"));
	if (cvar("hud_joke_debug") >= 3 && cltime > body.rs_lookdbg)
	{
		body.rs_lookdbg = cltime + 0.5;   // v_forward is the Head tag's, from the QP_Tag just above
		print(sprintf("survive: look, face along target %.2f (1 = straight at it), target %.0f u above\n", v_forward * normalize(d), d_z));
	}
	// Hold the neck where RS_Upright put it (else the head's weight slowly bends him over), turned toward d.
	if (body.rs_neck != '0 0 0') neck = RS_Seek(neck, body.rs_neck + normalize(d) * (3 * body.scale), 6, 120);
	else neck = RS_Seek(neck, neck + normalize(d) * (4 * body.scale), k, cap);
	RS_PushW(body, "helmet", neck, RS_Aim(body, "Head", d, k * 0.8, 6));
	if (d_z > 0) body.rs_lean = d;
};

// After getting up, a little routine instead of a dance: shake it off, look around confused,
// then turn to the camera and wave (nod with no arms).
// t from 0; from 1.1 s he keeps waving at the camera for as long as he stands there.
void(entity body, float t) RS_Idle =
{
	local vector chest, fwd, upv, side, cam, sh, hand, goal;
	local float i, s, w;
	s = body.scale;
	cam = getproperty(VF_ORIGIN);
	body.rs_bob = 0;
	chest = QP_Tag(body, qp_chest);
	body.rs_face = body.rs_lean = '0 0 0';
	if (t > 0.5) body.rs_face = cam - chest;   // turns his whole body to you before the wave
	fwd = v_forward;
	upv = v_up;
	side = v_right;
	if (t < 0.5)   // wet-dog shake, head lagging
	{
		w = sin(t * 40) * (1 - t);
		RS_Push(body, "chest", side * (w * 150));
		RS_Push(body, "helmet", side * (sin(t * 40 - 1.2) * (1 - t) * 220));
		return;
	}
	if (t < 1.1)   // where am I? head tilts one way, then the other
	{
		w = t < 0.8 ? 1 : -1;
		RS_Look(body, chest + fwd * (12 * s) + side * (w * 24 * s) + upv * (16 * s), 10, 160);
		return;
	}
	// Notices the camera: looks at it and waves with the arm on its side, happily bouncing at the knees.
	RS_Look(body, cam, 10, 160);
	body.rs_bob = sin(t * 9) * 2.5;   // RS_Upright adds it to the hips' height
	RS_Eyes(body, RS_HAPPY);
	if (!RS_Arms(body))
	{
		RS_Push(body, "helmet", upv * (sin(t * 10) * 90));   // a nod
		return;
	}
	if (!body.rs_wave)   // pick the arm on the camera's side once: facing it, the sides are a coin toss
	{
		body.rs_wave = 1 + ((cam - chest) * side > 0);
		if (body.rm_broken & (body.rs_wave == 2 ? RM_RIGHT_ARM : RM_LEFT_ARM)) body.rs_wave = 3 - body.rs_wave;
	}
	i = body.rs_wave == 2;   // 1 = right (+side)
	sh = QP_Tag(body, gettagindex(body, i ? "UpperArm_R" : "UpperArm_L"));
	hand = QP_Tag(body, gettagindex(body, i ? "Hand_R" : "Hand_L"));
	goal = sh + upv * (18 * s) + side * ((i ? 8 : -8) * s) + normalize(cam - sh) * (4 * s) + side * (sin(t * 11) * 9 * s);
	RS_Push(body, i ? "rforearm" : "lforearm", RS_Seek(hand, goal, 14, 320));
	// The other hand on his hip, elbow out.
	if (RS_Arms(body) == 2)
	{
		hand = QP_Tag(body, gettagindex(body, i ? "Hand_L" : "Hand_R"));
		goal = QP_Tag(body, qp_hip) + side * ((i ? -8 : 8) * s) + upv * (3 * s);
		RS_Push(body, i ? "lforearm" : "rforearm", RS_Seek(hand, goal, 10, 200));
	}
};

// A shin or forearm: the push moves its top joint to top, and a turn aims it from there toward where its far end
// (foot, hand) should be. Pushing alone swings the far end round the joint (2026-12-16 rsf: foot above the knee).
void(entity body, string nm, string bone, string end, vector top, vector far, float cap) RS_Limb =
{
	local vector a, w;
	a = QP_Tag(body, gettagindex(body, bone));
	w = crossproduct(normalize(QP_Tag(body, gettagindex(body, end)) - a), normalize(far - top)) * 8;
	if (vlen(w) > 6) w = normalize(w) * 6;
	RS_PushW(body, nm, RS_Seek(a, top, 5, cap), w);
};

// Getting up by himself, in two key poses before RS_Upright takes over: 0 = hands and knees, 1 = kneeling on
// one knee with the other foot forward and both hands on that knee. Offsets are [along h, to his right, up] in
// model units from the spot he started at (rs_base - h * 6); hands and knees sit on the ground, so they press
// into it as he rises. The front leg is one he still has.
void(entity body, float key, float cap) RS_GetUp =
{
	local vector b, h, r;
	local float s, f, y;
	s = body.scale;
	h = body.rs_h;
	r = [h_y, -h_x, 0];
	b = body.rs_base - h * (6 * s);
	f = 1;   // front leg's side
	if (body.rm_broken & RM_RIGHT_LEG) f = -1;
	#define RS_P(a, y, z) (b + h * ((a) * s) + r * ((y) * s) + '0 0 1' * ((z) * s))
	#define RS_K(nm, bone, a, y, z) RS_Push(body, nm, RS_Seek(QP_Tag(body, gettagindex(body, bone)), RS_P(a, y, z), 5, cap))
	#define RS_L(nm, bone, end, a, y, z, ea, ey, ez) RS_Limb(body, nm, bone, end, RS_P(a, y, z), RS_P(ea, ey, ez), cap)
	if (!key)
	{
		// Shins flat behind the knees; forearms straight down to the hands. One arm left: it goes under his chest.
		y = 6;
		if (RS_Arms(body) == 2) y = 11;
		RS_K("seat", "Hip", 0, 0, 15);
		RS_K("chest", "Spine1", 4, 0, 17);
		RS_K("helmet", "Neck", 19, 0, 22);
		RS_K("larm", "UpperArm_L", 15, -y, 21);
		RS_K("rarm", "UpperArm_R", 15, y, 21);
		if (!(body.rm_broken & RM_LEFT_ARM)) RS_L("lforearm", "LowerArm_L", "Hand_L", 15, -y, 10, 15, -y, 0);
		if (!(body.rm_broken & RM_RIGHT_ARM)) RS_L("rforearm", "LowerArm_R", "Hand_R", 15, y, 10, 15, y, 0);
		if (!(body.rm_broken & RM_LEFT_LEG)) { RS_K("lthigh", "UpperLeg_L", 0, -5, 14); RS_L("lshin", "LowerLeg_L", "Foot_L", 1, -5, 2, -10, -5, 3); }
		if (!(body.rm_broken & RM_RIGHT_LEG)) { RS_K("rthigh", "UpperLeg_R", 0, 5, 14); RS_L("rshin", "LowerLeg_R", "Foot_R", 1, 5, 2, -10, 5, 3); }
		return;
	}
	RS_K("seat", "Hip", 0, 0, 19);
	RS_K("chest", "Spine1", 1, 0, 23);
	RS_K("helmet", "Neck", 3, 0, 42);
	RS_K("larm", "UpperArm_L", 2, -11, 36);
	RS_K("rarm", "UpperArm_R", 2, 11, 36);
	// Hands down onto the front knee.
	if (!(body.rm_broken & RM_LEFT_ARM)) RS_L("lforearm", "LowerArm_L", "Hand_L", 9, -9 + 4 * f, 25, 12, 5 * f - 2, 17);
	if (!(body.rm_broken & RM_RIGHT_ARM)) RS_L("rforearm", "LowerArm_R", "Hand_R", 9, 9 + 4 * f, 25, 12, 5 * f + 2, 17);
	// Front leg: knee up, shin straight down to the foot. Back leg: knee on the ground under the hip, shin flat behind.
	if (!(body.rm_broken & RM_LEFT_LEG))
	{
		RS_K("lthigh", "UpperLeg_L", 0, -5, 18);
		if (f < 0) RS_L("lshin", "LowerLeg_L", "Foot_L", 12, -5, 15, 12, -5, 0);
		else RS_L("lshin", "LowerLeg_L", "Foot_L", -1, -5, 2, -11, -5, 3);
	}
	if (!(body.rm_broken & RM_RIGHT_LEG))
	{
		RS_K("rthigh", "UpperLeg_R", 0, 5, 18);
		if (f > 0) RS_L("rshin", "LowerLeg_R", "Foot_R", 12, 5, 15, 12, 5, 0);
		else RS_L("rshin", "LowerLeg_R", "Foot_R", -1, 5, 2, -11, 5, 3);
	}
	#undef RS_K
	#undef RS_L
	#undef RS_P
};

// Landed: ground under him? Then get up, on whatever he has left. Only no headroom keeps him lying down.
.float rs_lie, rs_daze, rs_wob, rs_doom, rs_try, rs_peak;
float(entity body) RS_TryStand =
{
	local vector seat, side, p;
	local float s, i;
	s = body.scale;
	seat = QP_Tag(body, qp_hip);
	traceline(seat + '0 0 4', seat - '0 0 1' * (30 * s), MOVE_NOMONSTERS, world);
	if (trace_startsolid || trace_fraction >= 1 || trace_plane_normal_z < 0.7) return FALSE;
	body.rs_gz = trace_endpos_z;
	// He gets up facing the way his head lies from his hips, and stands a little ahead of where his hips were.
	body.rs_h = QP_Tag(body, gettagindex(body, "Neck")) - seat;
	body.rs_h_z = 0;
	if (vlen(body.rs_h) < 4 * s) { QP_Tag(body, qp_chest); body.rs_h = v_forward; body.rs_h_z = 0; }
	body.rs_h = normalize(body.rs_h);
	body.rs_base = [seat_x, seat_y, body.rs_gz] + body.rs_h * (6 * s);
	traceline(seat + '0 0 6', seat + '0 0 1' * ((RS_Legs(body) ? 46 : 22) * s), MOVE_NOMONSTERS, world);
	body.rs_lie = trace_startsolid || trace_fraction < 1;
	// Only stand where he could: flat ground under the seat and both foot spots.
	QP_Tag(body, qp_chest);
	side = v_right;
	side_z = 0;
	side = normalize(side) * (5 * s);
	if (!RS_Flat(body.rs_base)) body.rs_lie = TRUE;
	// Room to stand, not a rail or a lip: a ring 12 u out must all be flat and level with him.
	for (i = 0; i < 8; i += 1)
	{
		p = body.rs_base + [cos(i * 0.785398), sin(i * 0.785398), 0] * (12 * s);
		if (!RS_Flat(p) || fabs(trace_endpos_z - body.rs_gz) > 4 * s) body.rs_lie = TRUE;
	}
	if (RS_Legs(body) == 2 && !(RS_Flat(body.rs_base + side) && RS_Flat(body.rs_base - side))) body.rs_lie = TRUE;
	body.rs_daze = 0.8 + random() * 0.8;
	body.rs_wob = body.rs_try = body.rs_wave = body.rs_relief = body.rs_said = 0;
	body.rs_face = body.rs_lean = body.rs_neck = '0 0 0';
	// Damage: a point per lost limb, one for a hard fall. At 3 he tries, fails and dies.
	i = (!!(body.rm_broken & RM_LEFT_ARM)) + (!!(body.rm_broken & RM_RIGHT_ARM)) + (!!(body.rm_broken & RM_LEFT_LEG)) + (!!(body.rm_broken & RM_RIGHT_LEG));
	i += body.rs_peak > 600;
	body.rs_doom = i >= 3;
	body.rs_state = RS_STAND;
	if (body.rs_lie && !body.rs_doom) { body.rs_state = RS_POSE; RS_Eyes(body, 0); }
	body.rs_at = cltime;
	if (cvar("hud_joke_debug") >= 2)
		print(sprintf("survive: landed with %g legs and %g arms, damage %g/3 (fastest %.0f u/s), %s\n", RS_Legs(body), RS_Arms(body), i, body.rs_peak,
			body.rs_doom ? "doomed" : body.rs_lie ? "no room or footing, posing where he lies" : "getting up"));
	if (cvar("hud_joke_debug") >= 2)
		print(sprintf("survive: ledge search missed: %g too fast (over 1200 u/s), %g only ramps near, %g no wall within 72 u, %g no flat top, %g top out of reach, %g just a step\n",
			body.rs_nfast, body.rs_nramp, body.rs_nwall, body.rs_ntop, body.rs_nreach, body.rs_nstep));
	return TRUE;
};

// hud_joke_debug 4: one line per sample with every joint, for tools/survive_frames.py to draw.
void(entity body, float t) RS_Rec =
{
	local string l;
	local float i;
	l = sprintf("rsf %g %.2f %.1f %.2f %.2f", body.rs_state, t, body.rs_gz, body.rs_h_x, body.rs_h_y);
	for (i = 0; i < 17; i += 1)
		l = strcat(l, sprintf(" %v", QP_Tag(body, gettagindex(body, RS_BONES[i]))));
	print(strcat(l, "\n"));
};

// Fear 0-1: rises fast, fades slowly.
void(entity body, float f) RS_Feel =
{
	local float m;
	body.rs_fear += (f - body.rs_fear) * (f > body.rs_fear ? 0.36 : 0.08);   // 1 - exp(-0.05 * 9 / 1.6) at 20 Hz
	m = 0;
	if (body.rs_fear > 0.3) m = 1;
	if (body.rs_fear > 0.72) m = 2;
	if (body.rs_state == RS_CLIMB) m = 3;
	if (m != body.rs_mood && cvar("hud_joke_debug") >= 2)
		print(sprintf("survive: mood %s, fear %.2f\n", m == 3 ? "straining" : m == 2 ? "terrified" : m == 1 ? "scared" : "calm", body.rs_fear));
	body.rs_mood = m;
};

// Hanging: four tries to get over the edge, each weaker than the last, unless a try finds super strength
// (15% a retry, 45% on the last). Might scales the pull's gain as well as its cap: the pulls are springs, and
// against his weight a spring settles short of its goal by g / k, so a higher cap alone changed nothing
// (2026-12-16 log: two super tries failed). rs_str is his own strength, 0.7-1.3, drawn at the catch.
.float rs_tries, rs_super, rs_str;
float(entity body) RS_Might =
{
	if (body.rs_super) return 3;
	return body.rs_str * (1 - 0.12 * body.rs_tries);
};

void(entity body, string why) RS_Try =
{
	body.rs_tries += 1;
	body.rs_at = cltime;
	if (body.rs_tries >= 4)
	{
		body.rs_held = 0;
		body.rs_state = RS_DONE;
		if (cvar("hud_joke_debug") >= 2) print(sprintf("survive: %s, gave up after %g tries\n", why, body.rs_tries));
		return;
	}
	body.rs_state = RS_HANG;
	if (!body.rs_super && random() < (body.rs_tries == 3 ? 0.45 : 0.15)) body.rs_super = TRUE;
	if (cvar("hud_joke_debug") >= 2)
		print(sprintf("survive: %s, try %g%s\n", why, body.rs_tries + 1, body.rs_super ? " with SUPER STRENGTH" : ""));
};

// Returns TRUE when it drove the body this sample (RM_Brace is then skipped).
float(entity body, vector pos, vector vel) RS_Survive =
{
	local float arm, left, i, t, s;
	local vector sh, hand, spot, chest, mid, n, up, neck;
	local string nm;
	if (body.rs_scream && cltime - body.rs_scream_at > 0.12)
	{
		stopsound(body, CHAN_VOICE);
		body.rs_scream = 0;
		body.rs_scream_next = cltime + 0.3;
	}
	if (cvar("cl_ragdoll_survive") <= 0 || body.rs_state == RS_DONE) return FALSE;
	RS_Ow(body);
	s = body.scale;
	up = '0 0 1';
	chest = QP_Tag(body, qp_chest);
	t = cltime - body.rs_at;
	if (cvar("hud_joke_debug") >= 4 && body.rs_state >= RS_POSE) RS_Rec(body, t);
	if (body.rs_state == RS_HANG) RS_Feel(body, 0.45 + 0.55 * min(1, t / 2.5));   // tiring grip
	else if (body.rs_state == RS_CLIMB) RS_Feel(body, 0.3);
	else if (body.rs_state == RS_FLY) RS_Feel(body, 0.6 + 0.4 * bound(0, -vel_z / 700, 1) + 0.06 * (4 - RS_Legs(body) - RS_Arms(body)));
	else RS_Feel(body, body.rs_state == RS_STAND ? 0.35 : 0);

	if (body.rs_state == RS_DYING)
	{
		// Last twitches, weaker and rarer, the head sagging; then limp for good.
		if (t > 1.3)
		{
			RS_Fall(body, "died");
			// Flatline (tools/ragman_fx.py), at the impact sounds' volume.
			if (!rs_flat_ready) { precache_sound("ragman/flatline.wav"); rs_flat_ready = TRUE; }
			pointsound(chest, "ragman/flatline.wav", bound(0, cvar("cl_ragdoll_impact_volume"), 1) * 0.65, ATTN_NORM);
			return FALSE;
		}
		if (random() < 0.5 - t * 0.3)
		{
			i = floor(random() * 4);
			sh = [random() * 2 - 1, random() * 2 - 1, random() * 0.6];
			// A broken-off forearm or shin lies apart from him: the stump twitches instead.
			if (i == 0) { nm = "lforearm"; if (body.rm_broken & RM_LEFT_ARM) nm = "larm"; }
			else if (i == 1) { nm = "rforearm"; if (body.rm_broken & RM_RIGHT_ARM) nm = "rarm"; }
			else if (i == 2) { nm = "lshin"; if (body.rm_broken & RM_LEFT_LEG) nm = "lthigh"; }
			else { nm = "rshin"; if (body.rm_broken & RM_RIGHT_LEG) nm = "rthigh"; }
			RS_Push(body, nm, sh * (90 * (1.3 - t)));
		}
		neck = QP_Tag(body, gettagindex(body, "Neck"));
		RS_Push(body, "helmet", RS_Seek(neck, neck - '0 0 6' * s, 3, 30));
		return TRUE;
	}
	if (body.rs_state == RS_STAND)
	{
		// Getting up is hard: dazed on the ground, then a slow rise (chest first) and a wobble before posing.
		if (t < body.rs_daze)
		{
			neck = QP_Tag(body, gettagindex(body, "Neck"));
			QP_Tag(body, qp_chest);
			if (body.rs_relief)   // made it up a ledge: catching his breath, head down, chest heaving
			{
				RS_Eyes(body, RS_RELIEVED);
				RS_Push(body, "chest", v_up * (sin(t * 9) * 45));
				RS_Push(body, "helmet", RS_Seek(neck, neck - v_up * (4 * s) + v_forward * (3 * s), 5, 60));
				return TRUE;
			}
			RS_Eyes(body, (t > body.rs_daze * 0.4) ? RS_DIZZY : RM_OUT);   // rebooting, then dizzy
			// Dizzy: the head goes round in circles.
			RS_Push(body, "helmet", RS_Seek(neck, neck + (v_right * cos(cltime * 7) + v_forward * sin(cltime * 7)) * (4 * s), 7, 80));
			return TRUE;
		}
		t -= body.rs_daze;
		RS_Eyes(body, body.rs_doom ? RS_STRAIN : 0);   // online; doomed ones strain
		if (body.rs_doom)
		{
			// Too broken to stand. Face down, he rocks and tries to roll onto his back (toward the camera, so you see
			// his face); the last try makes it. Face up, he tries to sit up and flops back. Then he gives up for good.
			sh = normalize(normalize(getproperty(VF_ORIGIN) - chest) + up * 1.5);
			QP_Tag(body, qp_chest);
			if (t < 1.4 && v_forward * sh < 0.75)
			{
				i = (body.rs_try ? 4 : 1.8) * (0.55 + 0.45 * sin(t * 11));   // rocking; too weak until the last try
				RS_PushW(body, "chest", '0 0 0', RS_Aim(body, "Spine2", sh, 3, i));
				RS_PushW(body, "seat", '0 0 0', RS_Aim(body, "Hip", sh, 2.5, i * 0.8));
				if (!body.rs_said && cvar("hud_joke_debug") >= 2) print("survive: trying to roll over\n");
				body.rs_said = TRUE;
			}
			else if (t < 1.4) RS_Upright(body, 60, 0.35 * min(1, t) + sin(cltime * 22) * 0.04);   // a sit-up that never comes
			else if (t < 2.0) return FALSE;   // flop
			else if (body.rs_try < 1)
			{
				body.rs_try += 1;
				body.rs_at = cltime;
				body.rs_daze = 0.5 + random() * 0.4;
				if (cvar("hud_joke_debug") >= 2) print("survive: tried and failed\n");
			}
			else
			{
				body.rs_state = RS_DYING;
				body.rs_at = cltime;
				if (cvar("hud_joke_debug") >= 2) print("survive: tried and failed, dying\n");
			}
			return TRUE;
		}
		// Hands and knees (1.1 s + 0.25 s rest), one knee (0.8 s + 0.3 s), then push up to standing.
		if (RS_Legs(body))
		{
			if (t < 1.35) { RS_GetUp(body, 0, 70); return TRUE; }
			if (t < 2.45) { RS_GetUp(body, 1, 60); return TRUE; }
			t -= 2.45;
			if (t > 0.6 && !RS_Footing(body, FALSE)) { RS_Fall(body, "lost his footing"); return FALSE; }
		}
		else if (t > 0.9 && !RS_Footing(body, FALSE)) { RS_Fall(body, "lost his footing"); return FALSE; }
		if (RS_Upright(body, 70, RS_Legs(body) ? 0.75 + 0.25 * min(1, t / 1.0) : min(1, t / 1.8)) && t > (RS_Legs(body) ? 1.0 : 1.8))
		{
			if (!body.rs_wob) body.rs_wob = cltime;
			if (cltime - body.rs_wob > 0.5)
			{
				body.rs_state = RS_POSE;
				body.rs_at = cltime;
				if (cvar("hud_joke_debug") >= 2) print("survive: up, shaking it off\n");
			}
		}
		else if (t > 5)
		{
			// Could not get up: struggle like a doomed one (roll over, try to sit up), then give up.
			body.rs_doom = TRUE;
			body.rs_try = 0;
			body.rs_at = cltime;
			body.rs_daze = 0.3;
			if (cvar("hud_joke_debug") >= 2) print("survive: could not get up, struggling\n");
		}
		return TRUE;
	}
	if (body.rs_state == RS_POSE || body.rs_state == RS_IDLE)
	{
		// Standing (or lying, legs gone) and showing off; then he holds still and the pile can put him to sleep.
		if (body.rs_lie)
		{
			// Lying, he has no footing test: without this, the waving arm (its velocity is set, not added) holds him
			// up in the air when he slides off. Nothing within 14 u under the seat, or 20 u from where he lay down, and he falls.
			spot = QP_Tag(body, qp_hip);
			traceline(spot, spot - '0 0 1' * (14 * s), MOVE_NOMONSTERS, world);
			n = spot - body.rs_base;
			n_z = 0;
			if (trace_fraction >= 1 || vlen(n) > 20 * s)
			{
				RS_Fall(body, sprintf("slid off while posing (ground %s under the seat, %.0f u from where he lay)", trace_fraction >= 1 ? "not within 14 u" : "there", vlen(n)));
				return FALSE;
			}
			if (t > 3.3) body.rs_state = RS_DONE;
		}
		else if (!RS_Footing(body, TRUE)) { RS_Fall(body, "lost his footing"); return FALSE; }
		else RS_Upright(body, 90, 1);
		RS_Idle(body, t);
		return TRUE;
	}
	// Stunned: limp for a moment after each impact (rm_next_hit is the impact time + 0.18).
	if (!body.rs_held && cltime < body.rm_next_hit + 0.07) return FALSE;

	if (!body.rs_held)
	{
		body.rs_state = RS_FLY;
		body.rs_peak = max(body.rs_peak, vlen(vel));
		if (vlen(vel) < 40 * s)
		{
			if (!body.rs_slow) body.rs_slow = cltime;
			if (cltime - body.rs_slow > 0.35 && RS_TryStand(body)) return TRUE;
		}
		else body.rs_slow = 0;
		chest = (QP_Tag(body, gettagindex(body, "UpperArm_L")) + QP_Tag(body, gettagindex(body, "UpperArm_R"))) * 0.5;
		if (cltime < body.rs_cool) return RS_Scared(body, vel);
		if (vlen(vel) > 1200) { body.rs_nfast += 1; return RS_Scared(body, vel); }   // was 700
		if (!RS_FindEdge(body, chest, vel)) return RS_Scared(body, vel);
		// Magnet: his chest is pulled to hanging distance below the edge, so the hands can get there. Only near it:
		// none past 36 u, full (k 8, 500 u/s) at the spot. At 72 u (the search range) it read as a yank.
		spot = body.rs_edge + body.rs_n * (12 * s) - '0 0 1' * (14 * s);
		arm = 1 - vlen(spot - chest) / (36 * s);
		if (arm > 0) RS_Push(body, "chest", vel + RS_Seek(chest, spot, 8, 500) * arm);
		// Reach both free hands for the edge; a hand that gets there holds on.
		for (i = 0; i < 2; i += 1)
		{
			left = i == 0;
			arm = left ? RM_LEFT_ARM : RM_RIGHT_ARM;
			if (body.rm_broken & arm) continue;
			sh = QP_Tag(body, gettagindex(body, left ? "UpperArm_L" : "UpperArm_R"));
			hand = QP_Tag(body, gettagindex(body, left ? "Hand_L" : "Hand_R"));
			spot = RS_Spot(body, sh);
			if (vlen(spot - hand) < 12 * s && vlen(spot - sh) < 34 * s)   // was 6 / 26
			{
				body.rs_held |= arm;
				if (left) body.rs_grip_l = spot; else body.rs_grip_r = spot;
				body.rs_state = RS_HANG;
				body.rs_at = cltime;
				body.rs_tries = body.rs_super = 0;
				body.rs_str = 0.7 + random() * 0.6;
				if (cvar("hud_joke_debug") >= 2) print(sprintf("survive: %s hand caught the ledge at %v\n", left ? "left" : "right", spot));
			}
			else RS_Push(body, left ? "lforearm" : "rforearm", vel + RS_Seek(hand, spot, 20, 600));   // was 12, 260
		}
		return TRUE;
	}

	// Holding on. The free hand keeps reaching for its spot; the held ones stay put.
	n = body.rs_n;
	for (i = 0; i < 2; i += 1)
	{
		left = i == 0;
		arm = left ? RM_LEFT_ARM : RM_RIGHT_ARM;
		if (body.rm_broken & arm) { body.rs_held = body.rs_held - (body.rs_held & arm); continue; }
		if (body.rs_held & arm)
		{
			RS_Hold(body, arm, left ? body.rs_grip_l : body.rs_grip_r);
			continue;
		}
		sh = QP_Tag(body, gettagindex(body, left ? "UpperArm_L" : "UpperArm_R"));
		hand = QP_Tag(body, gettagindex(body, left ? "Hand_L" : "Hand_R"));
		spot = RS_Spot(body, sh);
		if (vlen(spot - hand) < 12 * s)
		{
			body.rs_held |= arm;
			if (left) body.rs_grip_l = spot; else body.rs_grip_r = spot;
		}
		else RS_Push(body, left ? "lforearm" : "rforearm", RS_Seek(hand, spot, 20, 600));
	}
	if (!body.rs_held) return TRUE;
	mid = (body.rs_held & RM_LEFT_ARM) ? body.rs_grip_l : body.rs_grip_r;
	if (body.rs_held == (RM_LEFT_ARM | RM_RIGHT_ARM)) mid = (body.rs_grip_l + body.rs_grip_r) * 0.5;

	if (body.rs_state == RS_HANG)
	{
		RS_Eyes(body, body.rs_super ? RM_ZAP : body.rs_mood == 2 ? RS_TERRIFIED : RS_SCARED);
		// Scared: legs tremble harder as fear rises; the head glances down at the drop, then up at the ledge.
		for (i = 0; i < 2; i += 1)
			if (!(body.rm_broken & (i ? RM_RIGHT_LEG : RM_LEFT_LEG)))
				RS_Push(body, i ? "rshin" : "lshin", (n * sin(cltime * 23 + i * 2) + up * cos(cltime * 17 + i)) * (body.rs_fear * 90));
		body.rs_neck = '0 0 0';
		RS_Look(body, (cltime - body.rs_at) % 2.6 < 1.1 ? chest + n * (12 * s) - up * (40 * s) : mid + up * (10 * s), 8, 120);
		// Each try: hang 0.5 s, then pull the chest from below the hands to above the edge. Tries tire him (RS_Try).
		spot = mid + n * (5 * s) + up * ((-18 + 38 * bound(0, (t - 0.5) / (body.rs_super ? 0.4 : 0.9), 1)) * s);
		RS_Push(body, "chest", RS_Seek(chest, spot, 6 * RS_Might(body), 320 * RS_Might(body)));
		RS_Push(body, "seat", RS_Seek(QP_Tag(body, qp_hip), spot - up * (20 * s) + n * (3 * s), 5 * RS_Might(body), 240 * RS_Might(body)));
		if (chest_z > body.rs_top + 8 * s)
		{
			body.rs_state = RS_CLIMB;
			body.rs_at = cltime;
		}
		else if (t > 2.0) RS_Try(body, "could not pull up");
		return TRUE;
	}

	// RS_CLIMB: chest over the top, a knee onto the edge, then let go and stand on it. Straining: head up over the top.
	body.rs_neck = '0 0 0';
	RS_Eyes(body, body.rs_super ? RM_ZAP : RS_STRAIN);
	RS_Look(body, mid - n * (30 * s) + up * (14 * s), 8, 140);
	RS_Push(body, "chest", RS_Seek(chest, mid - n * (14 * s) + up * (20 * s), 6 * RS_Might(body), 300 * RS_Might(body)));
	// The seat's goal is well onto the top: made it needs the hips 4 u past the edge, and a goal 2 u past it never got there.
	RS_Push(body, "seat", RS_Seek(QP_Tag(body, qp_hip), mid - n * (14 * s) + up * (14 * s), 5 * RS_Might(body), 260 * RS_Might(body)));
	i = !!(body.rm_broken & RM_LEFT_LEG);   // swing the knee of a leg he still has
	if (!(body.rm_broken & (i ? RM_RIGHT_LEG : RM_LEFT_LEG)))
		RS_Push(body, i ? "rthigh" : "lthigh", RS_Seek(QP_Tag(body, gettagindex(body, i ? "UpperLeg_R" : "UpperLeg_L")), mid - n * (8 * s) + up * (6 * s), 6, 140));
	hand = QP_Tag(body, qp_hip);
	if (hand_z > body.rs_top + 2 * s && (hand - body.rs_edge) * n < -4 * s)
	{
		body.rs_held = 0;
		body.rs_at = cltime;
		body.rs_state = RS_DONE;
		if (RS_TryStand(body))   // on the ledge: same footing rules as any landing
		{
			body.rs_relief = TRUE;
			body.rs_daze = 1.1;
		}
		if (cvar("hud_joke_debug") >= 2) print("survive: made it\n");
	}
	else if (t > 1.6) RS_Try(body, "climb stalled");
	return TRUE;
};
