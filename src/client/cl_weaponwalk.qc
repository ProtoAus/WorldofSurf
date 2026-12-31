// Walking movement of the weapon in the hands.
// One clock, walk_phase, counts turns: one turn is one swing to the right, to the
// left and back. The side swing is one sine per turn, the feet are two sines per turn,
// so together they draw a flat lying eight around the place at rest.
// walk_level is the softened speed, 0 standing to 1 full running. It sets both how far
// and how fast the weapon swings, so any change of speed fades in or out without a jump.

vector walk_move;	// away from the place at rest: x front, y right, z up, in units
vector walk_turn;	// turned by: x muzzle up, y muzzle right, z lean right, in degrees

float walk_phase;	// where we are in the swing, 0 to 1
float walk_ease;	// first softening of the speed, 0 to 1
float walk_level;	// second softening, follows walk_ease, 0 to 1

// Back to standing: weapon at rest, nothing remembered.
void() Walk_Reset =
{
	walk_move = '0 0 0';
	walk_turn = '0 0 0';
	walk_phase = 0;
	walk_ease = 0;
	walk_level = 0;
};

// Once a frame: works out walk_move and walk_turn.
void(float dt, float speed, float amount) Walk_Step =
{
	local float want, before, k, fade, side, foot;

	// 320 is full running, anything faster counts the same
	want = bound(0, speed / 320, 1);

	// Soften the speed twice in a row, so that the change itself starts and ends softly.
	// This is the exact result after dt seconds, so the frame rate does not matter.
	// With 30 a full stop takes a little under 0.3 seconds.
	before = walk_level;
	k = 30 * dt;
	fade = pow(2.718282, -k);
	walk_level = want + (walk_level - want + k * (walk_ease - want)) * fade;
	walk_ease = want + (walk_ease - want) * fade;

	// Standing, and the rest of the movement is too small to see: be perfectly still.
	// The next walk then starts from the middle again.
	if (want == 0 && max(walk_ease, walk_level) < 0.002)
	{
		Walk_Reset();
		return;
	}

	// Full running makes 1.1 swings a second, slower walking fewer.
	// Take the middle of the old and new level, and keep only the part below one turn,
	// so the clock stays small and exact.
	walk_phase = walk_phase + 1.1 * dt * (before + walk_level) * 0.5;
	walk_phase = walk_phase - floor(walk_phase);

	// One side swing and two steps per turn, both from -1 to 1 at full running
	side = sin(walk_phase * 6.283185) * walk_level * amount;
	foot = sin(walk_phase * 12.566371) * walk_level * amount;

	// These are half widths: from end to end it is twice as much
	walk_move_x = 0;
	walk_move_y = side * 0.9;
	walk_move_z = foot * 0.15;
	walk_turn_x = foot * 0.45;
	walk_turn_y = side * 0.35;
	walk_turn_z = side * 0.5;
};
