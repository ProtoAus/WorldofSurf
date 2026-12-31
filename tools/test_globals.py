#!/usr/bin/env python3
"""Two files of one program must not use the same global variable by accident.

fteqcc makes one variable of two without a word.  cl_explode.qc and cl_xmas.qc both
had an xp_n: clearing the Christmas decorations emptied the list of explosions, and
no map explosion showed from 0.1.91 on.

    python3 tools/test_globals.py          checks client, server and menu
    python3 tools/test_globals.py --self   checks this script

A second declaration that is meant (a file needs a variable of a later file) goes
into MEANT, with the file that owns it.
"""
import collections
import pathlib
import re
import sys

SRC = pathlib.Path(__file__).resolve().parents[1] / "src"
PROGRAMS = ("cl_progs.src", "sv_progs.src", "m_progs.src")
MEANT = {
    "cl_progs.src": {
        "bomb_cooluntil": "cl_bomb.qc", "bomb_cur": "cl_bomb.qc", "sc_held": "cl_scores.qc",
        "taso_i": "cl_tasoptui.qc", "taso_state": "cl_tasoptui.qc", "tasu_open": "cl_tasui.qc",
        "ui_ze_state": "cl_zoneedit.qc", "ze_tdname": "cl_zoneedit.qc",
        "clframetime": "the engine", "trace_surfacename": "the engine",
        "ss_map": "cl_savesync.qc and cl_soundscape.qc: both keep the name of the map in it",
    },
    "m_progs.src": {
        "ms_consent": "m_main.qc", "mh_mode": "m_home.qc", "mh_modes_has": "m_home.qc",
        "pf_cm": "cl_profile.qc", "pf_cs": "cl_profile.qc",
    },
}
TYPES = r"(?:float|vector|string|entity|int|__int|double|strbuf|hashtable)"
ONE = r"\s*\**\s*(\w+)\s*(?:\[[^\]]*\])?\s*(?:=[^,]*)?"
DECL = re.compile(r"\s*(?:(?:var|static|nosave|noref|local)\s+)*" + TYPES + r"\b(" + ONE + r"(?:," + ONE + r")*)\s*$", re.S)


def globals_of(text):
    """Names of the variables that a file declares outside its functions."""
    text = re.sub(r'"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'|//[^\n]*|/\*.*?\*/', lambda m: '""' if m[0][0] in "\"'" else " ", text, flags=re.S)
    text = re.sub(r"^[ \t]*#(?:[^\n\\]|\\.)*(?:\\\n[^\n]*)*", " ", text, flags=re.M)
    depth, out = 0, []
    for c in text:
        if c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
        elif depth == 0:
            out.append(c)
    names = set()
    for part in "".join(out).split(";"):
        m = DECL.match(part)
        if m:
            names.update(re.match(r"\s*\**\s*(\w+)", one)[1] for one in re.sub(r"\[[^\]]*\]", "", m[1]).split(","))
    return names


def files_of(program):
    for line in (SRC / program).read_text("latin-1").splitlines():
        line = line.split("//")[0].strip()
        if line.endswith(".qc") and not line.startswith("defs/"):
            yield (SRC / line).resolve()


def clashes(files):
    where = collections.defaultdict(set)
    for path, text in files:
        for name in globals_of(text):
            where[name].add(path)
    return {n: sorted(f) for n, f in where.items() if len(f) > 1}


def self_test():
    a = 'float x, y; vector *p; vector *q;\nvoid() F = { local float z; };\n.float field;\n#define float k;\n'
    assert globals_of(a) == {"x", "y", "p", "q"}, globals_of(a)
    assert globals_of("float c = '\"'; float d; vector v = '0 0 1';") == {"c", "d", "v"}
    assert globals_of('float a = 3, b[4];  // float c;\n/* float d; */ string s = "float e;";') == {"a", "b", "s"}
    assert globals_of("float(float n) G;\nvoid(vector o, float n) H = { };\nentity e;") == {"e"}
    assert clashes([("one", a), ("two", "float y;")]) == {"y": ["one", "two"]}
    print("PASS self test")


def main():
    if sys.argv[1:] == ["--self"]:
        return self_test()
    bad = 0
    for program in PROGRAMS:
        files = [(p.name, p.read_text("latin-1")) for p in files_of(program)]
        found = clashes(files)
        for name, places in sorted(found.items()):
            if name not in MEANT.get(program, {}):
                bad += 1
                print(f"{program}: {name} is one variable in {', '.join(places)}")
        for name in sorted(set(MEANT.get(program, {})) - set(found)):
            print(f"{program}: {name} is no longer declared twice, take it out of MEANT")
        total = sum(len(globals_of(t)) for _, t in files)
        print(f"{program}: {len(files)} files, {total} globals, {len(found)} in more than one file")
    print("FAIL" if bad else "PASS")
    return bad


if __name__ == "__main__":
    sys.exit(1 if main() else 0)
