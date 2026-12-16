/* P2409: opt-in Source puzzle rooms. The map adapter selects the mutable
   entities AFTER linking. Leave static scenery, destinations, paths and
   immutable output rows shared. No allocation per frame, no dimension bits.
   Private entities must retire in place, never remove themselves. */
void() SV_TpChainInvalidate;
entity puzzle_templates;
float puzzle_count;
.string pz_class, pz_name;
.float pz_move, pz_model, pz_solid, pz_nextthink, pz_ownrows;
.float(entity to, float changed) pz_send;
.entity pz_copy;
.entity pz_lights, pz_lightnext, pz_viewer;
.float pz_lightdirty, pz_lightsent;

void() SV_PuzzleReset =
{
	puzzle_active = FALSE;
	puzzle_count = 0;
	puzzle_templates = world;
};

// The original is a dormant spawn image. Keep the BSP hull, I/O and authored
// pose in the image; no rendering, tracing, touch or think until instantiated.
void(entity t) SV_PuzzleRegister =
{
	local entity o;
	t.pz_class = t.classname;
	t.pz_name = t.targetname;
	t.pz_move = t.movetype;
	t.pz_model = t.modelindex;
	t.pz_solid = t.solid;
	t.pz_nextthink = t.nextthink;
	t.pz_send = t.SendEntity;
	for (o = t.vbsp_io_out; o; o = o.vbsp_io_next)
		if (o.vbsp_io_times > 0 || o.vbsp_io_target == "!self") t.pz_ownrows = TRUE;
	t.classname = "puzzle_template";
	t.targetname = "";
	t.solid = SOLID_NOT;
	t.movetype = MOVETYPE_NONE;
	t.modelindex = t.nextthink = 0;
	t.SendEntity = __NULL__;
	setorigin(t, t.origin);
	t.puzzle_next = puzzle_templates;
	puzzle_templates = t;
	puzzle_count++;
};

// Only counted or self-targeted chains have per-room mutable state. Preserve
// authored row order and reuse these edicts across repeated restarts.
void(entity e, entity old) SV_PuzzleRows =
{
	local entity o, n, last, nx;
	last = world;
	for (o = e.vbsp_io_out; o; o = o.vbsp_io_next)
	{
		nx = old ? old.vbsp_io_next : world;
		n = old ? old : spawn();
		copyentity(o, n);
		n.owner = e;
		if (last) last.vbsp_io_next = n;
		else e.vbsp_io_out = n;
		last = n;
		old = nx;
	}
};

void(entity p, entity e, float on) SV_PuzzleChannel =
{
	local entity saved;
	local float fl;
	if (e.vbsp_snd_wav == "") return;
	saved = msg_entity;
	msg_entity = p;
	fl = SOUNDFLAG_UNICAST | SOUNDFLAG_RELIABLE;
	if (on)
		sound(e, CHAN_VOICE, e.vbsp_snd_wav, e.vbsp_snd_vol, e.vbsp_snd_atten,
		      e.vbsp_snd_pitch, fl | (e.vbsp_snd_loop ? SOUNDFLAG_FORCELOOP : 0));
	else stopsound(e, CHAN_VOICE, SOUNDFLAG_UNICAST);
	msg_entity = saved;
};

void(entity e, float on) SV_PuzzleSound =
{
	local entity p;
	for (p = SV_PlNext(world); p; p = SV_PlNext(p))
		if ((p.puzzle_view ? p.puzzle_view : num_for_edict(p)) == e.puzzle_slot)
			SV_PuzzleChannel(p, e, on);
};

// Break and Kill leave an inert node in the owner's list until reset. The
// same edict can still be referenced by pending I/O or a train child.
void(entity e) SV_PuzzleRetire =
{
	if (e.classname == "ambient_generic") SV_AmbientStop(e);
	e.classname = "puzzle_retired";
	e.targetname = "";
	e.solid = SOLID_NOT;
	e.movetype = MOVETYPE_NONE;
	e.modelindex = e.nextthink = 0;
	e.SendEntity = __NULL__;
	e.touch = SUB_Null;
	setorigin(e, e.origin);
};

// A pending Close from the previous trip must not close a new or reused
// player's lift. Cancel both command-clock and normal delayed inputs first.
void(entity p) SV_PuzzleCancel =
{
	local entity d, nx, e;
	for (d = find(world, classname, "vbsp_iodelay"); d; d = nx)
	{
		nx = find(d, classname, "vbsp_iodelay");
		if (d.enemy != p && (!d.puzzle_caller || d.puzzle_caller.puzzle_slot != num_for_edict(p))) continue;
		if (d.pc_on) sv_pc_live = max(0, sv_pc_live - 1);
		remove(d);
	}
	for (e = p.puzzle_parts; e; e = e.puzzle_next)
		if (e.classname == "ambient_generic" && e.vbsp_snd_wav != "")
			SV_AmbientStop(e);
};

void(entity p) SV_PuzzleDrop =
{
	local entity e, nx, o, no;
	SV_PuzzleCancel(p);
	for (e = p.puzzle_parts; e; e = nx)
	{
		nx = e.puzzle_next;
		if (e.pz_ownrows)
			for (o = e.vbsp_io_out; o; o = no)
			{
				no = o.vbsp_io_next;
				remove(o);
			}
		remove(e);
	}
	SV_TpChainInvalidate();
	p.puzzle_parts = p.pz_lights = p.pz_viewer = world;
	if (lody_map) p.lody_myhinge = p.lody_myslider = p.lody_riders = world;
	p.puzzle_view = 0;
	dprint(sprintf("puzzle: room %g retired\n", num_for_edict(p)));
};

// The adapter may remap parent links through template.pz_copy only during
// this synchronous second pass, after every copy for this player exists.
void(entity p) SV_LodyBindRoom;
void(entity p) SV_PuzzleSpawn =
{
	local entity t, e, prev, old, rows;
	if (!puzzle_active || !puzzle_templates || p.classname != "player" || !p.acct_here) return;
	if (p.puzzle_parts) SV_PuzzleCancel(p);
	p.pz_lights = world;
	p.pz_lightdirty++;
	p.puzzle_view = 0;
	old = p.puzzle_parts;
	prev = world;
	for (t = puzzle_templates; t; t = t.puzzle_next)
	{
		e = old ? old : spawn();
		old = e.puzzle_next;
		rows = e.vbsp_io_out;
		copyentity(t, e);
		e.puzzle_slot = num_for_edict(p);
		e.pvsflags &= ~PVSF_NOREMOVE; // switching rooms must remove the previous owner's geometry
		t.pz_copy = e;
		e.puzzle_next = world;
		if (prev) prev.puzzle_next = e;
		else p.puzzle_parts = e;
		prev = e;
		e.classname = t.pz_class;
		e.targetname = t.pz_name;
		e.movetype = t.pz_move;
		e.modelindex = t.pz_model;
		e.solid = t.pz_solid;
		e.SendEntity = t.pz_send;
		if (e.SendEntity) e.SendFlags = 0xffffff;
		e.nextthink = t.pz_nextthink;
		if (t.pz_ownrows) SV_PuzzleRows(e, rows);
		if (e.classname == "light")
		{
			e.pz_lightnext = p.pz_lights;
			p.pz_lights = e;
		}
		if (e.classname == "ambient_generic")
		{
			e.vbsp_snd_src = e;
			if (!(e.spawnflags & SF_AMBIENT_STARTSILENT)) SV_AmbientPlay(e);
		}
		setorigin(e, e.origin);
	}
	SV_TpChainInvalidate();
	if (lody_map) SV_LodyBindRoom(p);
	for (t = puzzle_templates; t; t = t.puzzle_next) t.pz_copy = world;
	dprint(sprintf("puzzle: room %g reset, %g parts\n", num_for_edict(p), puzzle_count));
};

// QW svc_lightstyle (protocol.h), the same reliable state as the shared
// lightstyle builtin but addressed to one viewer. Repaint on camera changes.
void(entity p) SV_PuzzleView =
{
	local entity who, e, saved;
	who = p;
	if (p.run_sp_phase == 1 && p.pb_watch && p.pb_watch.puzzle_parts &&
	    p.run_sp_uid == stof(infokey(p.pb_watch, "*userid"))) who = p.pb_watch;
	p.puzzle_view = (who == p) ? 0 : num_for_edict(who);
	if (who != p.pz_viewer)
	{
		if (p.pz_viewer)
			for (e = p.pz_viewer.puzzle_parts; e; e = e.puzzle_next)
				if (e.classname == "ambient_generic") SV_PuzzleChannel(p, e, FALSE);
		for (e = who.puzzle_parts; e; e = e.puzzle_next)
			if (e.vbsp_snd_on) SV_PuzzleChannel(p, e, TRUE);
		p.pz_viewer = who;
	}
	else if (p.pz_lightsent == who.pz_lightdirty) return;
	p.pz_lightsent = who.pz_lightdirty;
	saved = msg_entity;
	msg_entity = p;
	for (e = who.pz_lights; e; e = e.pz_lightnext)
	{
		WriteByte(MSG_ONE, 12);
		WriteByte(MSG_ONE, e.style);
		WriteString(MSG_ONE, (e.spawnflags & 1) ? "a" : "m");
	}
	msg_entity = saved;
};

void() SV_PuzzleFrame =
{
	local entity p;
	for (p = SV_PlNext(world); p; p = SV_PlNext(p))
	{
		if (p.puzzle_parts && p.acct_here) SV_PuzzleView(p);
	}
};
