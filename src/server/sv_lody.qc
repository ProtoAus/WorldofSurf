/* surf_lodypreview, VBSP v20. The puzzle's inputs, delays, paths and
   destinations come from the lump. The exceptional parts below are only
   valid for this layout; keep other maps on the conservative mover policy. */
#define LODY_TRAINS 10
#define LODY_BEAMS 6
entity lody_trains[LODY_TRAINS], lody_beams[LODY_BEAMS];
entity lody_hinge, lody_slider;
float lody_train_n, lody_beam_n, lody_styles;
.float lody_fire_until;
.entity lody_next;
.entity lody_parent;
.vector lody_offset, lody_start, lody_end;
.float lody_next_hurt, lody_heat, lody_cool;
void() SV_PlayerRespawn;

void() SV_LodyReset =
{
	local string crc;
	lody_map = FALSE;
	if (mapname == "surf_lodypreview")
	{
		crc = infokey(world, "*mapcrc");
		lody_map = (crc == "08de57b2");
		dprint(sprintf("preview: mapcrc %s, puzzle support %g\n", crc, lody_map));
	}
	SV_PuzzleReset();
	puzzle_active = (lody_map && infokey(world, "*puzzle_slots") == "1");
	if (lody_map && !puzzle_active) print("preview: shared puzzles (split screen or older server engine)\n");
	if (puzzle_active || infokey(world, "fs_puzzles") != "")
		forceinfokey(world, "fs_puzzles", puzzle_active ? "1" : "");
	lody_train_n = lody_beam_n = lody_styles = 0;
	lody_hinge = lody_slider = lody_beam_gate = world;
	if (lody_map || infokey(world, "fs_lody") != "")
		forceinfokey(world, "fs_lody", lody_map ? "1" : "");
};

void(entity p) SV_LodyPlayerReset =
{
	p.lody_beam_until = p.lody_next_hurt = p.lody_heat = p.lody_cool = 0;
};

// These three one-shot buttons re-lock their doors. Without rearming both
// the button and its rows, the next player (or a retry) can never get in.
float(entity e) SV_LodyRepeat =
{
	if (e.classname == "func_button") return e.model == "*116" || e.model == "*119" || e.model == "*126";
	if (e.classname == "func_door_rotating") return e.model == "*117";
	return e.classname == "trigger_multiple" && e.model == "*125";
};

void() SV_LodyButton =
{
	if (SV_LodyRepeat(self)) self.wait = (self.model == "*119") ? 12 : 62;
	// Otherwise the next press only returns the button; rapid use queues
	// stale delayed Close or Disable inputs across the next player's trip.
	if (self.model == "*3" || self.model == "*4")
	{
		self.spawnflags &= ~SF_BUTTON_TOGGLE;
		self.wait = (self.model == "*3") ? 35 : 6;
	}
};

// Source trigger_hurt applies half a second's worth per pulse. Keep dwell
// and the boiler's escalating rate on the player, not on a shared trigger.
void() SV_LodyHurt =
{
	local float rate;
	if (other.classname != "player" || other.movetype != MOVETYPE_WALK || other.health <= 0 ||
	    other.run_pmhold || other.lody_next_hurt > time || SV_Key2(self.StartDisabled, self.startdisabled))
		return;
	rate = self.lody_rate;
	if (self.model == "*131")
	{
		if (time >= self.lody_fire_until) return;
		if (other.lody_cool > time) rate = other.lody_heat;
		other.lody_heat = min(rate * 2, self.lody_cap);
		other.lody_cool = time + 3;
	}
	other.lody_next_hurt = time + 0.5;
	other.health = min(other.max_health, other.health - rate * 0.5);
};

float() SV_LodySpawn =
{
	local float bit;
	if (!lody_map) return FALSE;
	if (self.classname == "light")
	{
		// Eight lamps but only two baked layers. An empty lightstyle is full
		// intensity, not black. Keep one controller per style, never touch 0.
		bit = (self.style == 32) ? 1 : ((self.style == 33) ? 2 : 0);
		if (!bit || self.targetname == "" || (lody_styles & bit))
			remove(self);
		else
		{
			lody_styles |= bit;
			lightstyle(self.style, (self.spawnflags & 1) ? "a" : "m");
		}
		return TRUE;
	}
	if (self.classname == "trigger_hurt" && self.model != "")
	{
		SV_BindInvisibleBrush();
		SV_TrigSolid();
		self.movetype = MOVETYPE_NONE;
		self.touch = SV_LodyHurt;
		return TRUE;
	}
	if (self.solid != SOLID_BSP) return FALSE;
	if (self.classname == "func_movelinear" && self.model == "*1")
	{
		self.vbsp_mv_kind = MVK_LINEAR;
		self.vbsp_mv_state = TS_AT_BOTTOM;
		self.vbsp_door_slide = TRUE;
		self.vbsp_door_closed = self.origin;
		self.vbsp_door_open = self.origin - '0 0 1' * self.movedistance;
		return TRUE;
	}
	if (self.classname == "func_rotating" && self.model == "*140")
	{
		self.avelocity_y = self.maxspeed;
		self.think = SV_FunhouseRotate;
		SV_FunhouseRotate();
		return TRUE;
	}
	if (self.classname == "func_door_rotating")
	{
		self.vbsp_door_rotate = TRUE;
		self.vbsp_door_closed = self.angles;
		self.vbsp_door_open = self.angles + '0 1 0' * self.distance;
		if (self.spawnflags & 1024) lody_hinge = self; // 1024: opens at a touch
		return TRUE;
	}
	if (self.classname == "func_door")
	{
		// Both are vertical. FTE's size includes one extra unit at each end.
		self.vbsp_door_slide = TRUE;
		self.vbsp_door_closed = self.origin;
		self.vbsp_door_open = self.origin + '0 0 1' * (self.size_z - 2 - self.lip);
		if (self.spawnflags & 1)
		{
			// The boiler entry starts open. Keep it open after the reset, too:
			// otherwise its four-second auto-close strands the next group.
			self.vbsp_mv_wait = -1;
			self.vbsp_mv_state = TS_AT_TOP;
			setorigin(self, self.vbsp_door_open);
		}
		else if (self.spawnflags & 1024) lody_slider = self;
		return TRUE;
	}
	return FALSE;
};

float(entity t, string in, string pm, entity act) SV_LodyInput =
{
	// Only these four props animate in place. Keep their static vcollides;
	// never replace them with non-solid props to make a sequence play.
	if (in == "setanimation" && t.classname == "prop_dynamic_override" &&
	    (t.targetname == "spawn_suitmachine" || substring(t.targetname, 0, 13) == "combinedancer"))
		return SV_ModelAnim(t, pm);
	// The boiler enables its volume halfway through the sequence but never
	// disables it. End its lethal window when the last fires go out at 60s.
	if (in == "enable" && t.classname == "trigger_hurt" && t.model == "*131")
		t.lody_fire_until = time + 30;
	if (t.classname == "light" && (t.style == 32 || t.style == 33))
	{
		if (in == "turnon") t.spawnflags &= ~1;
		else if (in == "turnoff") t.spawnflags |= 1;
		else if (in == "toggle") t.spawnflags ^= 1;
		else return FALSE;
		if (t.puzzle_slot) act.pz_lightdirty++;
		else lightstyle(t.style, (t.spawnflags & 1) ? "a" : "m");
		return TRUE;
	}
	if (t == lody_beam_gate && act && act.classname == "player")
	{
		// Enabling the whole room for one beam hit resets bystanders. Keep
		// the window local; a late Disable must not cancel a newer contact.
		if (in == "enable") act.lody_beam_until = time + 0.25;
		else if (in != "disable") return FALSE;
		return TRUE;
	}
	if (in == "setscale" && t.classname == "env_sprite" && t.targetname == "spawn_portalsprite")
	{
		// This one sprite starts at 0.25 and only receives 5 and 0.25.
		t.vbsp_fx_cls = FX_CLS_SPRITE;
		t.vbsp_fx_ev = bound(1, rint(stof(pm) * 4), 20);
		if (!t.SendEntity) t.vbsp_fx_on = TRUE;
		t.SendFlags = t.SendEntity ? LAS_SF_STATE : (LAS_SF_STATE | LAS_SF_ID);
		t.SendEntity = SV_FxSend;
		t.pvsflags = PVSF_IGNOREPVS;
		return TRUE;
	}
	return FALSE;
};

// Fixed orientation, directly parented BSP triggers only. Trk_Pose is the
// same path evaluation used to draw the train in csprogs. Position differences
// use the editor frame, NOT node zero: several start thousands of units away.
float(entity e, entity p) SV_LodyTrainChild =
{
	return e.classname == "trigger_teleport" && e.solid == SOLID_BSPTRIGGER &&
	       e.target == "laststage_fail" && (p.spawnflags & SF_TRACKTRAIN_FIXEDORIENT);
};

void(entity e, entity p) SV_LodyRide =
{
	if (lody_train_n >= LODY_TRAINS) return;
	e.lody_parent = p;
	e.lody_offset = e.origin - p.trk_o0;
	lody_trains[lody_train_n++] = e;
};

void() SV_LodyFollowers =
{
	local float i;
	local entity e, p, pl;
	if (puzzle_active && puzzle_templates)
	{
		for (pl = SV_PlNext(world); pl; pl = SV_PlNext(pl))
			for (e = pl.lody_riders; e; e = e.lody_next)
			{
				if (e.lody_parent.SendEntity != SV_TrkSend)
				{
					e.solid = SOLID_NOT;
					continue;
				}
				Trk_Pose(e.lody_parent, time);
				setorigin(e, trk_o + e.lody_offset);
			}
		return;
	}
	for (i = 0; i < lody_train_n; i++)
	{
		e = lody_trains[i];
		if (!e || wasfreed(e) || e.touch != trigger_teleport_touch) continue;
		p = e.lody_parent;
		if (!p || wasfreed(p) || p.SendEntity != SV_TrkSend)
		{
			e.solid = SOLID_NOT;
			continue;
		}
		Trk_Pose(p, time);
		setorigin(e, trk_o + e.lody_offset);
	}
};

void() SV_LodyLink =
{
	local entity e, a, b;
	SV_LodyFollowers();
	e = SV_FindByName("saw2boilerdoorclose", world);
	if (e && SV_LodyRepeat(e)) e.wait = 70; // reopen at 65.5, then allow the next group
	lody_beam_gate = SV_FindByName("stage3_telefail", world);
	for (e = find(world, classname, "env_beam"); e; e = find(e, classname, "env_beam"))
	{
		if (!SV_IOHasOutput(e, "ontouchedbyentity") || lody_beam_n >= LODY_BEAMS) continue;
		a = SV_FindByName(e.lody_from, world);
		b = SV_FindByName(e.lody_to, world);
		if (!a || !b) continue;
		e.lody_start = a.origin;
		e.lody_end = b.origin;
		lody_beams[lody_beam_n++] = e;
	}
	dprint(sprintf("preview: %g moving resets, %g trip beams, light mask %g\n", lody_train_n, lody_beam_n, lody_styles));
};

// Only the reviewed mutable graph is instanced. The six fixed beams already
// use a per-player crossing latch; keep those and their landing shared.
void() SV_LodyRooms =
{
	local entity t;
	local string c;
	for (t = nextent(world); t; t = nextent(t))
	{
		c = t.classname;
		if (c == "func_button" || c == "func_door" || c == "func_door_rotating" ||
		    c == "func_movelinear" || c == "func_breakable" || c == "trigger_hurt" ||
		    c == "trigger_once" || c == "ambient_generic" || c == "light" ||
		    c == "env_fire" || c == "point_tesla" || c == "env_sprite" ||
		    (c == "env_beam" && t.targetname == "spawn_laser1") ||
		    (c == "trigger_multiple" && (t.model == "*125" || t.model == "*121")) ||
		    (c == "func_rotating" && t.model == "*140") ||
		    (c == "trigger_teleport" && (t.model == "*5" || t.model == "*137" || t.lody_parent)) ||
		    (c == "prop_dynamic_override" && (t.targetname == "spawn_suitmachine" ||
		                                    substring(t.targetname, 0, 13) == "combinedancer")) ||
		    t.SendEntity == SV_TrkSend)
			SV_PuzzleRegister(t);
	}
	print(sprintf("preview: private puzzle rooms (%g parts per player)\n", puzzle_count));
	// A listen player can already exist when the late entity pass runs.
	for (t = SV_PlNext(world); t; t = SV_PlNext(t)) SV_PuzzleSpawn(t);
};

void(entity p) SV_LodyBindRoom =
{
	local entity e;
	p.lody_myhinge = lody_hinge.pz_copy;
	p.lody_myslider = lody_slider.pz_copy;
	p.lody_riders = world;
	for (e = p.puzzle_parts; e; e = e.puzzle_next)
		if (e.SendEntity == SV_TrkSend) e.trk_t0 = time;
	for (e = p.puzzle_parts; e; e = e.puzzle_next)
	{
		if (e.lody_parent)
		{
			e.lody_parent = e.lody_parent.pz_copy;
			e.lody_next = p.lody_riders;
			p.lody_riders = e;
			Trk_Pose(e.lody_parent, time);
			setorigin(e, trk_o + e.lody_offset);
		}
		// Always send the initial effect states, even when a previous
		// attempt or spectator camera left different settings on the client.
		if (e.classname == "env_sprite") SV_LodyInput(e, "setscale", "0.25", p);
		else if (e.classname == "env_fire" || e.classname == "point_tesla")
		{
			e.vbsp_fx_cls = SV_FxClass(e);
			e.vbsp_fx_on = SV_FxStartOn(e, e.vbsp_fx_cls);
			e.vbsp_fx_dis = (e.StartDisabled || e.startdisabled);
			e.pvsflags = PVSF_IGNOREPVS;
			e.SendEntity = SV_FxSend;
			e.SendFlags = LAS_SF_ID | LAS_SF_STATE;
		}
		else if (e.classname == "env_beam") SV_LaserInput(e, (e.spawnflags & 1) ? "turnon" : "turnoff");
	}
};

// MOVETYPE_PUSH solids do not receive ordinary trigger touches. Test the
// actual brush (not its rotated bounding box) with a one-unit contact skin.
void(entity e, entity p) SV_LodyDoorTouch =
{
	local entity save;
	if (!e || wasfreed(e) || e.solid != SOLID_BSP || e.vbsp_mv_locked || e.vbsp_mv_state != TS_AT_BOTTOM) return;
	if (vlen(p.origin - e.origin) > 200) return;
	save = other;
	other = e;
	tracebox(p.origin, p.mins - '1 1 1', p.maxs + '1 1 1', p.origin, MOVE_OTHERONLY, p);
	other = save;
	if (!trace_startsolid && !trace_allsolid && trace_fraction >= 1) return;
	// The leaf extends west from the hinge. Swing away from contact; a
	// fixed positive yaw pushes someone approaching from the south back.
	if (e == lody_hinge || e == p.lody_myhinge)
		e.vbsp_door_open_y = e.vbsp_door_closed_y + ((p.origin_y < e.origin_y) ? -e.distance : e.distance);
	SV_DoorOpen(e, p);
};

void(entity p) SV_LodyContacts =
{
	local entity e, save;
	local float i;
	if (p.movetype != MOVETYPE_WALK || p.run_pmhold || !vbsp_io_on) return;
	if (p.health <= 0)
	{
		SV_PlayerRespawn();
		return;
	}
	SV_LodyDoorTouch(puzzle_active ? p.lody_myhinge : lody_hinge, p);
	SV_LodyDoorTouch(puzzle_active ? p.lody_myslider : lody_slider, p);
	if (!lody_beam_gate || wasfreed(lody_beam_gate) || p.lody_beam_until > time) return;
	if (vlen(p.origin - lody_beam_gate.origin) > 400) return;
	for (i = 0; i < lody_beam_n; i++)
	{
		e = lody_beams[i];
		if (wasfreed(e) || e.classname != "env_beam") continue;
		if (e.SendEntity ? !e.vbsp_las_on : !(e.spawnflags & 1)) continue;
		save = other;
		other = p;
		traceline(e.lody_start, e.lody_end, MOVE_OTHERONLY, world);
		other = save;
		if (trace_ent != p) continue;
		SV_FireOutput(e, "OnTouchedByEntity", p);
		break;
	}
};
