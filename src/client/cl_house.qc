// P2415: player.iqm has no bones. Keep one centre of mass, one velocity and
// one spinning hull in the cosmetic crash scene. Never move the live player.
.vector house_spin, house_vel;
.float house_sound, house_asleep;

// Enclose the pitched/rolled body (31 or 22.5 above its feet). The horizontal
// footprint is symmetric, so yaw alone doesn't enlarge it against the wall.
vector(entity e, vector angles) House_Extent =
{
	local vector a;
	makevectors(angles);
	a = [fabs(v_up_x), fabs(v_up_y), fabs(v_up_z)];
	return a * e.house_half + 15 * [sqrt(max(0, 1 - a_x*a_x)), sqrt(max(0, 1 - a_y*a_y)), sqrt(max(0, 1 - a_z*a_z))];
};

void(entity e, vector feet, vector normal, vector vel, float duck) House_Spawn =
{
	local float into, speed;
	setmodel(e, duck ? "models/player_duck.iqm" : "models/player.iqm");
	e.colormap = e.qr_slot;
	e.scale = 1;
	e.glowmod = '0.032 0.032 0.032';
	setorigin(e, feet);
	e.house_half = duck ? 22.5 : 31;
	e.house_centre = feet + [0, 0, e.house_half + 0.25];
	e.house_spin = [300, 140, -210];
	// The wall detector already found the first contact. Reflect only its
	// inward component; keep part of the sideways slide. A fail has no wall.
	into = max(0, -(vel * normal));
	e.house_vel = vel * 0.55 + normal * (into * 1.08);
	speed = vlen(e.house_vel);
	if (speed > 680) e.house_vel *= 680 / speed;
	if (into > 0)
	{
		e.house_vel_z = max(e.house_vel_z, min(260, 100 + into * 0.2));
		e.house_sound = cltime + 0.09;
		Hats_KnockOff(e.qr_slot - 1, e, feet + [0, 0, 2 * e.house_half], vel, normal);
	}
	if (cvar("hud_joke_debug")) print(sprintf("house: one body slot %g, into %.1f, rebound %.1f\n", e.qr_slot, into, e.house_vel * normal));
};

void(entity e) House_Frame =
{
	local float dt, left, speed;
	local vector extent, turn, n;
	left = min(0.1, clframetime);
	while (left > 0 && !e.house_asleep)
	{
		dt = min(left, 1 / 120);
		left -= dt;
		turn = e.angles + dt * e.house_spin;
		extent = House_Extent(e, turn);
		e.house_vel_z -= 800 * dt;
		tracebox(e.house_centre, -extent, extent, e.house_centre + e.house_vel * dt, MOVE_NOMONSTERS, world);
		if (trace_startsolid || trace_allsolid)
		{
			// Not enough room to turn: keep the previous orientation.
			extent = House_Extent(e, e.angles);
			tracebox(e.house_centre, -extent, extent, e.house_centre + e.house_vel * dt, MOVE_NOMONSTERS, world);
			if (trace_startsolid || trace_allsolid) break;
		}
		else e.angles = turn;
		e.house_centre = trace_endpos;
		if (trace_fraction >= 1) continue;
		n = trace_plane_normal;
		e.house_centre += n * 0.15;
		speed = max(0, -(e.house_vel * n));
		e.house_vel = (e.house_vel + n * speed) * 0.76 + n * (speed * 0.48);
		e.house_spin *= -0.63;
		if (speed > 65 && cltime >= e.house_sound)
		{
			QP_ImpactSound(e.house_centre, bound(0, speed / 550, 1), TRUE);
			e.house_sound = cltime + 0.12;
			if (cvar("hud_joke_debug")) print(sprintf("house: bounce %.1f at %v\n", speed, e.house_centre));
		}
		if (n_z > 0.7 && vlen(e.house_vel) < 23) e.house_asleep = TRUE;
	}
	makevectors(e.angles);
	setorigin(e, e.house_centre - v_up * e.house_half);
};
