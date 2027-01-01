#!/usr/bin/env python3
"""Run the P3071 parts of sv_entities.qc in standalone qclib qcvm.

Pass fteqcc and qcvm. Real: SV_FireOutputBody, SV_TestActivator, SV_RayBox, SV_SpRotAnchor, SV_SpDoorSet, SV_SpDoorArrive,
SV_SpParentName, SV_SpDoorLoads, SV_SpDoorStays.
Probes: delivery, filters, the mover's clock (constant speed up to a stop). No engine, map or network.
--baseline FILE takes a pre-P3071 sv_entities.qc, runs the output part only and expects the intro switch to undo itself.
"""
import argparse
from pathlib import Path
import re
import subprocess
import tempfile

SOURCE = Path(__file__).resolve().parents[1] / 'src/server/sv_entities.qc'


def body(text, name):
    m = list(re.finditer(r'^(float|void|entity|string)\([^\n]*\) ' + name + r' =\n\{', text, re.M))[-1]
    return text[m.start():text.index('\n};', m.start()) + 3] + '\n'


PRE = '''
void(...) print = #1;
entity() spawn = #3;
string(float n) ftos = #2;
float(float v) fabs = { return v < 0 ? 0 - v : v; };
float(float v) floor = { local float i; for (i = -9; i < 9; i = i + 1) if (v < i + 1) return i; return 9; }; // whole turns only
entity self, world;
float time;
.string classname, targetname, vbsp_io_name, vbsp_io_param, vbsp_io_input, want, log;
.entity owner, enemy, vbsp_io_out, vbsp_io_next, to, puzzle_caller;
.float nextthink, puzzle_slot, vbsp_io_times, vbsp_io_delay, pc_on, pc_due, pc_ord, pc_clk, pc_next, pc_tick, freed;
.void() think;
const float TRUE = 1, FALSE = 0, VBSP_IO_MAXDEPTH = 32;
float vbsp_io_depth, vbsp_io_depth_max, vbsp_io_depth_hit, sv_pc_ord;
string vbsp_io_value;
float trail;                    // the rows delivered, a digit each
.float mark;
string(string s) strtolower = { return s; };
string(string f, ...) sprintf = { return f; };
string(string a, string b) strcat = { return a; };
void(string s, ...) dprint = {};
float(string s) SV_CensusAdd = { return FALSE; };
float(entity e) wasfreed = { return e.freed; };
void(entity d) SV_BankSnapshot = {};
float(entity e) SV_PcBornTick = { return 0; };
float(entity o, entity act, string v) SV_PcEligible = { return FALSE; };
float(float f) rint = { return f; };
void() SV_IODelayThink = {};
float(float a, float b) max = { return a > b ? a : b; };
float(float a, float b) min = { return a < b ? a : b; };
float(entity f, entity act) SV_FilterPasses = { return f.want == act.targetname; };
void(entity src, string name, entity act) SV_FireOutputBody;
void(entity f, entity act) SV_TestActivator;
void(entity s, string n, entity act) SV_FireOutput = { SV_FireOutputBody(s, n == "OnPass" ? "onpass" : (n == "OnFail" ? "onfail" : n), act); };
void(entity o, entity act) SV_IODeliver =
{
	trail = trail * 10 + o.mark;
	if (o.vbsp_io_input == "testactivator")
		DELIVER_TEST
	else if (o.vbsp_io_input == "name")
		act.targetname = o.vbsp_io_param;
	else if (o.vbsp_io_input == "fire")
		SV_FireOutput(o.to, "ontrigger", act);
};
'''
OLD = '{ if (SV_FilterPasses(o.to, act)) SV_FireOutput(o.to, "OnPass", act); else SV_FireOutput(o.to, "OnFail", act); }'

MOVER = '''
.float vbsp_sp_kind, vbsp_sp_th0, vbsp_sp_w0, vbsp_sp_wt, vbsp_sp_t0, vbsp_sp_stopping, vbsp_sp_stopat, vbsp_sp_max, vbsp_sp_door, vbsp_sp_doort;
.float vbsp_sp_cl, SendFlags, movedistance, vbsp_mv_state, vbsp_mv_stay, vbsp_mv_wait, spawnflags;
.entity vbsp_mv_act;
const float SPK_LIN = 2, SF_DOOR_NOAUTORETURN = 32, TS_AT_BOTTOM = 0, TS_GOING_UP = 1, TS_AT_TOP = 2, TS_GOING_DOWN = 3;
float vbsp_sp_wnow;
void() SV_SpWake = {};
void(entity e, float v) SV_SpLinSet = {};
float(entity e) SV_SpLinEta = { return 0; };
float(entity e, float t) SV_SpRotTheta =
{
	local float th;
	th = e.vbsp_sp_th0 + e.vbsp_sp_w0 * (t - e.vbsp_sp_t0);
	vbsp_sp_wnow = e.vbsp_sp_w0;
	if (e.vbsp_sp_stopping)
	if ((e.vbsp_sp_w0 > 0 && th >= e.vbsp_sp_stopat) || (e.vbsp_sp_w0 < 0 && th <= e.vbsp_sp_stopat))
	{
		vbsp_sp_wnow = 0;
		return e.vbsp_sp_stopat;
	}
	return th;
};
void(entity t, entity act) SV_DoorClose;
.string model, parentname;
.float solid;
.entity link;
entity first;
const float SOLID_NOT = 0;
entity(entity e) nextent = { return e ? e.link : first; };
string(string s, float a, float n) substring = { return s == "prop_dynamic" ? "prop_" : "other"; };
float(string s, string f, float a) strstrofs = { return -1; };
entity(string n, entity from) SV_FindByName =
{
	local entity e;
	for (e = nextent(from); e; e = nextent(e))
		if (n != "" && e.targetname == n)
			return e;
	return world;
};
'''

CASES = '''
float bad;
void(float ok, string label) check = { if (!ok) { bad = bad + 1; print("FAIL ", label, "\\n"); } else print("PASS ", label, "\\n"); };
// The standalone qcvm has ten edicts: a source without rows carries its first one itself.
entity(entity src, string name, string input, entity dest, string param, float mark_) out =
{
	local entity o, p;
	o = src.vbsp_io_out ? spawn() : src; o.vbsp_io_name = name; o.vbsp_io_input = input; o.to = dest; o.vbsp_io_param = param; o.mark = mark_; o.vbsp_io_times = -1;
	if (!src.vbsp_io_out) src.vbsp_io_out = o;
	else { for (p = src.vbsp_io_out; p.vbsp_io_next; p = p.vbsp_io_next); p.vbsp_io_next = o; }
	return o;
};
void() main =
{
	local entity pl, door, no, yes, relay;
	pl = spawn(); door = spawn(); no = spawn(); yes = spawn(); relay = spawn();
	no.want = "no"; yes.want = "yes";
	out(no, "onpass", "name", world, "yes", 3);
	out(yes, "onpass", "name", world, "no", 4);
	out(door, "onlockeduse", "testactivator", no, "", 1);
	out(door, "onlockeduse", "testactivator", yes, "", 2);
	pl.targetname = "no";
	trail = 0; SV_FireOutputBody(door, "onlockeduse", pl);
	SWITCH
};
'''
NEW_CASES = '''
	check(pl.targetname == "yes", "one use: no to yes");
	check(trail == 123, "both judged before either is heard");
	SV_FireOutputBody(door, "onlockeduse", pl);
	check(pl.targetname == "no", "second use: yes to no");
	check(io_test_n == 0 && !io_test_on && vbsp_io_depth == 0, "nothing left over");
	out(relay, "ontrigger", "fire", door, "", 5);
	door.vbsp_io_name = "ontrigger";
	door.vbsp_io_next.vbsp_io_name = "ontrigger";
	out(relay, "ontrigger", "mark", world, "", 6);
	trail = 0; SV_FireOutputBody(relay, "ontrigger", pl);
	check(pl.targetname == "yes" && trail == 51236, "a nested fire answers at its own end");
	SV_TestActivator(yes, pl);
	check(pl.targetname == "no", "outside a fire (a delayed row) it answers at once");

	check(fabs(SV_RayBox('0 0 0', '80 0 0', '40 -5 -5', '60 5 5') - 0.5) < 0.001, "ray meets the box");
	check(SV_RayBox('50 0 0', '80 0 0', '40 -5 -5', '60 5 5') == 0, "from inside it");
	check(SV_RayBox('0 0 0', '30 0 0', '40 -5 -5', '60 5 5') < 0, "out of reach");
	check(SV_RayBox('0 9 0', '80 0 0', '40 -5 -5', '60 5 5') < 0, "beside it");
	check(SV_RayBox('100 0 0', '80 0 0', '40 -5 -5', '60 5 5') < 0, "behind");

	local entity d;
	d = relay; d.vbsp_sp_kind = 1; d.vbsp_sp_door = TRUE; d.vbsp_sp_max = 180; d.movedistance = -360; d.vbsp_mv_stay = TRUE;
	time = 10; d.vbsp_mv_state = TS_GOING_UP; SV_SpDoorSet(d, 1);
	check(d.vbsp_sp_doort == 12 && SV_SpRotTheta(d, 11) == -180 && SV_SpRotTheta(d, 99) == -360, "a full turn and no further");
	time = 12; SV_SpDoorArrive(d); SV_SpRotAnchor(d);
	check(d.vbsp_mv_state == TS_AT_TOP && !d.vbsp_sp_doort && SV_SpRotTheta(d, 50) == -360, "open at -360, not at 0");
	time = 14; SV_DoorClose(d, world);
	check(SV_SpRotTheta(d, 15) == -180 && SV_SpRotTheta(d, 99) == 0 && d.vbsp_sp_doort == 16, "and the whole turn back");
	time = 16; SV_SpDoorArrive(d);
	check(d.vbsp_mv_state == TS_AT_BOTTOM, "closed");
	d.vbsp_mv_stay = FALSE; d.vbsp_mv_wait = 4; d.movedistance = 90;
	time = 20; d.vbsp_mv_state = TS_GOING_UP; SV_SpDoorSet(d, 1); time = 20.5; SV_SpDoorArrive(d);
	check(d.vbsp_sp_doort == 24.5, "waits");
	time = 24.5; SV_SpDoorArrive(d);
	check(d.vbsp_mv_state == TS_GOING_DOWN && d.vbsp_sp_doort == 25, "and comes back by itself");
	d.vbsp_mv_state = TS_GOING_UP; d.spawnflags = 32; SV_SpDoorArrive(d);
	check(!d.vbsp_sp_doort, "a toggle door stays");

	// a door (no), a turning bar on it (yes), something on the bar (relay), a second door (door) on a frozen thing (pl)
	first = no; no.link = yes; yes.link = relay; relay.link = door; door.link = pl; pl.link = world;
	no.targetname = "door1"; no.vbsp_sp_door = no.vbsp_sp_kind = 1;
	yes.targetname = "bar"; yes.parentname = "door1"; yes.vbsp_sp_kind = 1; yes.model = "*2";
	relay.targetname = ""; relay.parentname = "bar"; relay.vbsp_sp_kind = relay.vbsp_sp_door = 0; relay.model = "*3";
	relay.classname = "trigger_multiple"; relay.solid = 1;
	door.targetname = "door2"; door.vbsp_sp_door = door.vbsp_sp_kind = 1; door.parentname = "pl"; pl.targetname = "pl";
	SV_SpDoorLoads();
	check(SV_SpDoorStays(no) != "", "a trigger two below holds the door");
	check(SV_SpDoorStays(door) == "what it rides stays", "a door on something frozen stays");
	no.vbsp_sp_door = 1; relay.classname = "prop_dynamic"; relay.solid = 0; SV_SpDoorLoads();
	check(SV_SpDoorStays(no) == "", "a prop that lets players through does not");
	relay.solid = 6; SV_SpDoorLoads();
	check(SV_SpDoorStays(no) != "", "a solid prop does");
	no.vbsp_sp_door = 1; relay.parentname = ""; relay.targetname = "door1"; SV_SpDoorLoads();
	check(SV_SpDoorStays(no) == "its name is something frozen's too", "nor one that shares its name");
	print(bad ? "BAD\\n" : "complete\\n");
'''
OLD_CASES = '''
	check(pl.targetname == "no" && trail == 1324, "baseline: the second test undoes the first");
	print(bad ? "BAD\\n" : "complete\\n");
'''
CLOSE = '''
void(entity t, entity act) SV_DoorClose = { t.vbsp_mv_state = TS_GOING_DOWN; SV_SpDoorSet(t, 0); };
'''


def main():
    a = argparse.ArgumentParser(description=__doc__)
    a.add_argument('qcc', type=Path)
    a.add_argument('qcvm', type=Path)
    a.add_argument('--baseline', type=Path)
    a = a.parse_args()
    text = (a.baseline or SOURCE).read_text('latin1')
    if a.baseline:
        prog = (PRE.replace('DELIVER_TEST', OLD).replace('void(entity f, entity act) SV_TestActivator;\n', '') + body(text, 'SV_FireOutputBody') + CASES.replace('SWITCH', OLD_CASES))
    else:
        prog = PRE.replace('DELIVER_TEST', 'SV_TestActivator(o.to, act);')
        prog += re.search(r'^#define IO_TESTMAX.*?(?=^void)', text, re.M | re.S)[0]
        prog += body(text, 'SV_TestActivator') + body(text, 'SV_FireOutputBody') + body(text, 'SV_RayBox') + MOVER
        prog += ''.join(body(text, n) for n in ('SV_SpRotAnchor', 'SV_SpDoorSet', 'SV_SpDoorArrive', 'SV_SpParentName', 'SV_SpDoorStays', 'SV_SpDoorLoads')) + CLOSE
        prog += CASES.replace('SWITCH', NEW_CASES)
    with tempfile.TemporaryDirectory() as t:
        w = Path(t)
        (w / 'progs.src').write_text('progs.dat\ntest.qc\n')
        (w / 'test.qc').write_text(prog, 'latin1')
        r = subprocess.run([a.qcc.resolve(), '-Tfte', '-srcfile', 'progs.src'], cwd=w, capture_output=True, text=True, timeout=20)
        if r.returncode:
            raise SystemExit(r.stdout[-3000:] + r.stderr)
        r = subprocess.run([a.qcvm.resolve(), 'progs.dat'], cwd=w, capture_output=True, text=True, timeout=20)
    print(r.stdout)
    if r.returncode or 'FAIL' in r.stdout or 'complete' not in r.stdout:
        raise SystemExit('FAILED, qcvm rc %s\n' % r.returncode + r.stderr)


if __name__ == '__main__':
    main()
