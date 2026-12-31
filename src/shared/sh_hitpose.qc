// P2540: the hit pose. The server tests a stick against the body Ragdoll Man draws, not an upright stand-in:
// thirteen joints, linear in inputs both sides have every tick (tools/hitpose_fit.py fits sh_hitpose_fit.qc to
// recorded client poses: 1-4 u rms in the air and on a ramp, ~9 u at the feet in a walking stride).
// cl_hitbox.qc draws the same; sv_stick.qc records the inputs per tick for lag compensation.
#define HP_HIP 0
#define HP_KNEE_L 1
#define HP_FOOT_L 2
#define HP_KNEE_R 3
#define HP_FOOT_R 4
#define HP_NECK 5
#define HP_HEAD 6
#define HP_SHOULDER_L 7
#define HP_ELBOW_L 8
#define HP_HAND_L 9
#define HP_SHOULDER_R 10
#define HP_ELBOW_R 11
#define HP_HAND_R 12
#define HP_JOINTS 13
#define HP_AIR_UP 5.5          // cl_stride.qc RM_LivePose's rm_air rates
#define HP_AIR_DOWN 6.5
#define HP_RIDE_UP 9           // cl_ride.qc RM_Ramp's rm_carve rates
#define HP_RIDE_DOWN 10
#define HP_SWING_LEAD 0.05     // a viewer draws a remote swing from its arrival, its body cl_body_delay (Body_Delay) behind
vector hp_j[HP_JOINTS];        // HP_Joints' result: x forward along the yaw, y left, z up from the feet
float hp_swing;                // HP_Joints' swing weight: the arms' bend is a guess, so they thicken by 2

float(float t) HP_Ease = { t = bound(0, t, 1); return t * t * (3 - 2 * t); };

// One axis of one joint: the table's ten inputs (tools/hitpose_fit.py).
float(float i, float a, float c, float b, float sg, vector nl, float ps, float pc) HP_Row =
{
	return hp_w[i] + hp_w[i + 1] * a + hp_w[i + 2] * c + b * (hp_w[i + 3] * sg + hp_w[i + 4] * nl_y + hp_w[i + 5] * fabs(nl_y)
	       + hp_w[i + 6] * nl_x + hp_w[i + 7] * (nl_z - 0.55)) + hp_w[i + 8] * ps + hp_w[i + 9] * pc;
};

// pose = [air (rm_air, before the ease), ride (rm_carve), view pitch]; n = the ramp normal (world, '0 0 0' off a
// ramp); swing = [stick weapon or 0, swing age, alt]; hull = standing or ducked height (a duck scales the pose).
void(vector pose, vector n, float yaw, vector swing, float hull) HP_Joints =
{
	local float a, b, sg, p, ps, pc, j, i, base, m;
	local vector nl, grip, angle, body, dir;
	makevectors([0, yaw, 0]);
	nl = [n * v_forward, -(n * v_right), n_z];
	a = HP_Ease(pose_x);
	b = HP_Ease(pose_y) * HP_Ease(3 * fabs(nl_y));
	sg = nl_y > 0 ? 1 : (nl_y < 0 ? -1 : 0);
	p = pose_z - 360 * floor((pose_z + 180) / 360);            // as cl_stride.qc: VectorAngles gives 0..360
	p = bound(-85, p, 85) * (0.72 * 3.141593 / 180);           // the head's turn: spine 0.18 + neck 0.54 of the pitch
	ps = sin(p); pc = 1 - cos(p);
	base = swing_x ? HP_JOINTS * 30 : 0;
	for (j = 0; j < HP_JOINTS; j += 1)
	{
		i = base + j * 30;
		hp_j[j] = [HP_Row(i, a, pose_y, b, sg, nl, ps, pc), HP_Row(i + 10, a, pose_y, b, sg, nl, ps, pc),
		           HP_Row(i + 20, a, pose_y, b, sg, nl, ps, pc) * (hull / 62)];
	}
	hp_swing = 0;
	if (!swing_x || swing_y <= 0 || swing_y >= STICK_SWING) return;
	// A swing's gloves are on the grip, as cl_carry.qc RM_SwingGrip puts them: Stick_Frame's hand about the chest
	// (Stick_Chest, 17 below the hull top), the right glove 2.6 up the shaft and the left 3.9 down it.
	angle = Stick_Frame(swing_x, swing_y, swing_z, pose_z, grip, body);
	grip_z += hull - 17;
	makevectors([angle_x, angle_y, 0]);
	dir = [v_forward_x, v_forward_y, v_forward_z];     // yaw relative to the look: already this frame's x/y
	m = hp_swing = 1 - max(HP_Ease(1 - swing_y / 0.025), HP_Ease((swing_y - 0.43) / 0.2));       // RM_SwingPose's rm_swing_free
	// The ramp-side glove stays braced (rm_hold): the left one on a ramp to the left (nl_y < 0), else the right.
	a = m * (nl_y > 0 ? 1 - b : 1);
	hp_j[HP_HAND_R] += (grip + dir * 2.6 - hp_j[HP_HAND_R]) * a;
	hp_j[HP_ELBOW_R] += ((hp_j[HP_SHOULDER_R] + hp_j[HP_HAND_R]) * 0.5 - '0 0 3' - hp_j[HP_ELBOW_R]) * a;
	a = m * (nl_y < 0 ? 1 - b : 1);
	hp_j[HP_HAND_L] += (grip - dir * 3.9 - hp_j[HP_HAND_L]) * a;
	hp_j[HP_ELBOW_L] += ((hp_j[HP_SHOULDER_L] + hp_j[HP_HAND_L]) * 0.5 - '0 0 3' - hp_j[HP_ELBOW_L]) * a;
};

// The pieces between joints, in world space from the feet: HP_Piece(k) for k < HP_PIECES sets hp_a, hp_b (a sphere
// when equal) and hp_r. A ground pose spreads the legs and gloves by the stride the server cannot phase.
#define HP_PIECES 10
vector hp_a, hp_b, hp_f, hp_l, hp_feet;
float hp_r, hp_ground;
// After HP_Joints: the frame the pieces are placed in.
void(vector feet, float yaw, float air) HP_Place =
{
	makevectors([0, yaw, 0]);
	hp_f = v_forward; hp_l = -v_right; hp_feet = feet;
	hp_ground = 1 - HP_Ease(air);
};
vector(vector p) HP_World = { return hp_feet + hp_f * p_x + hp_l * p_y + [0, 0, p_z]; };
void(float k) HP_Piece =
{
	local vector hip;
	hip = hp_j[HP_HIP];
	if (k == 0) { hp_a = hp_b = HP_World(hp_j[HP_HEAD] + (hp_j[HP_HEAD] - hp_j[HP_NECK]) * 0.6); hp_r = 7; return; }
	if (k == 1) { hp_a = HP_World(hip + (hp_j[HP_NECK] - hip) * 0.1); hp_b = HP_World(hp_j[HP_NECK]); hp_r = 10; return; }
	if (k == 2) { hp_a = HP_World(hp_j[HP_SHOULDER_L]); hp_b = HP_World(hp_j[HP_ELBOW_L]); hp_r = 5 + 2 * hp_ground + 2 * hp_swing; return; }
	if (k == 3) { hp_a = HP_World(hp_j[HP_ELBOW_L]); hp_b = HP_World(hp_j[HP_HAND_L]); hp_r = 4.5 + 4 * hp_ground + 2 * hp_swing; return; }
	if (k == 4) { hp_a = HP_World(hp_j[HP_SHOULDER_R]); hp_b = HP_World(hp_j[HP_ELBOW_R]); hp_r = 5 + 2 * hp_ground + 2 * hp_swing; return; }
	if (k == 5) { hp_a = HP_World(hp_j[HP_ELBOW_R]); hp_b = HP_World(hp_j[HP_HAND_R]); hp_r = 4.5 + 4 * hp_ground + 2 * hp_swing; return; }
	if (k == 6) { hp_a = HP_World(hip + '0 5 0'); hp_b = HP_World(hp_j[HP_KNEE_L]); hp_r = 5.5 + 4 * hp_ground; return; }
	if (k == 7) { hp_a = HP_World(hp_j[HP_KNEE_L]); hp_b = HP_World(hp_j[HP_FOOT_L]); hp_r = 5 + 6 * hp_ground; return; }
	if (k == 8) { hp_a = HP_World(hip - '0 5 0'); hp_b = HP_World(hp_j[HP_KNEE_R]); hp_r = 5.5 + 4 * hp_ground; return; }
	hp_a = HP_World(hp_j[HP_KNEE_R]); hp_b = HP_World(hp_j[HP_FOOT_R]); hp_r = 5 + 6 * hp_ground;
};
