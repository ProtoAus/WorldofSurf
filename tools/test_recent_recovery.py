#!/usr/bin/env python3
"""P2397: exercise the actual history request lifecycle under standalone qclib.

No network or simulated clicks. Stub the clock, URI transport and JSON fields;
the request lifecycle and filtered row index are cl_recent.qc from this checkout.
"""
import argparse
from pathlib import Path
import re
import subprocess
import tempfile

CLIENT = Path(__file__).resolve().parents[1] / 'src/client'
STUBS = '''
#define FALSE 0
void() StartFrame = {}; void() PlayerPreThink = {}; void() PlayerPostThink = {};
void() ClientKill = {}; void() ClientConnect = {}; void() PutClientInServer = {};
void() ClientDisconnect = {}; void() SetNewParms = {}; void() SetChangeParms = {};
float cltime, gate_state, asked, valid, limit_seen, offset_seen;
string query_seen;
void(string s) puts = #1;
string(string a, ...) strcat = #10;
float(string a, string b) strcmp = #11;
float(string a, string b) strcasecmp = #11; // lowercase fixture values
string(string s) strdecolorize = { return s; };
string(string s) strtolower = { return s; };
string(string s, float start, float size) substring = {
    if (s == "surf_z" || s == "surf_a") return "surf_";
    if (s == "bhop_x") return "bhop_";
    return s;
};
int(int root, float idx) json_get_child_at_index = { return 10i + (int)idx; };
int(int row) Profile_JsonInteger = {
    if (row == 10i) return 1400i;
    if (row == 11i || row == 13i) return 1200i;
    return 900i;
};
float(float a, float b) max = { return a > b ? a : b; };
string(string name) cvar_string = { return "server"; };
string(string fmt, string query, float limit, float start) sprintf = {
    query_seen = query; limit_seen = limit; offset_seen = start; return fmt;
};
float() Profile_Gate = { return gate_state; };
float(string url) Profile_Get = { asked += 1; return asked; };
void(int root) json_free = {};
int(string data) json_parse = { if (valid) return 1i; return 0i; };
int(int root, string name) json_find_object_child = {
    if (root >= 10i) return root;
    if (!strcmp(name, "v")) return 2i;
    if (!strcmp(name, "recent")) return valid == 2 ? 0i : 3i;
    if (!strcmp(name, "only")) return 4i;
    if (!strcmp(name, "player")) return 5i;
    if (!strcmp(name, "who")) return valid == 2 ? 6i : 0i;
    return 1i;
};
float(int i) json_get_float = { return (i == 2i) ? 1 : 12; };
float(int i) json_get_length = { return 1; };
string(int i) json_get_string = {
    if (i == 3i) return "records";
    if (i == 4i) return "wr";
    if (i == 10i) return "surf_z";
    if (i == 11i) return "bhop_x";
    if (i == 12i) return "surf_a";
    if (i == 13i) return "agtricks";
    return "0123456789ab";
};
'''
SCENARIO = '''
void() main =
{
    recent_kind = "records";
    cltime = 7;
    Recent_Update();
    if (strcmp(query_seen, "server/api/board?recent=records")) return;
    Recent_Reply(400, "");
    cltime = 66;
    Recent_Update();
    if (recent_state != PFS_FAIL || asked != 1 || recent_retry_at != 67) return;
    cltime = 67;
    Recent_Update();
    Recent_Update();
    if (asked != 2 || offset_seen != 0 || recent_req != 2) return;
    Recent_Clear();
    recent_who = "0123456789ab";
    recent_firsts = 1;
    Recent_Ask(12);
    valid = 2;
    Recent_Reply(0, "old profile");
    if (recent_state != PFS_FAIL || recent_retry_at != 127 || recent_root) return;
    cltime = 127;
    Recent_Update();
    if (asked != 4 || offset_seen != 12 || limit_seen != 32 || recent_req != 4) return;
    if (strcmp(query_seen, "server/api/board?recent=records&player=0123456789ab&only=wr")) return;
    valid = 1;
    Recent_Reply(0, "upgraded");
    cltime = 200;
    Recent_Update();
    if (recent_state != PFS_OK || asked != 4 || !recent_root) return;
    puts("PASS upgrade: one retry on the same page and scope, then stop\\n");
    Recent_Ask(0);
    Recent_Reply(503, "");
    cltime = 229;
    Recent_Update();
    if (asked != 5 || recent_retry_at != 230) return;
    cltime = 230;
    Recent_Update();
    if (asked != 6) return;
    cltime = 243;
    Recent_Update();
    if (recent_req || recent_retry_at != 273) return;
    gate_state = PFS_NOTERMS;
    cltime = 300;
    Recent_Update();
    if (recent_state != PFS_NOTERMS || asked != 6 || recent_retry_at) return;
    gate_state = 0;
    Recent_Update();
    if (asked != 7 || !recent_req) return;
    gate_state = PFS_NODIR;
    Recent_Update();
    if (recent_req || recent_state != PFS_NODIR) return;
    puts("PASS timeout, consent, directory and transport gates\\n");
    gate_state = 0;
    Recent_Update();
    Recent_Reply(404, "");
    if (recent_state != PFS_OK) return;
    recent_kind = "played";
    Recent_Ask(0);
    Recent_Reply(404, "");
    if (recent_state != PFS_FAIL || recent_retry_at) return;
    Recent_Ask(0);
    valid = 0;
    Recent_Reply(0, "malformed");
    cltime = 500;
    Recent_Update();
    if (asked != 10 || recent_state != PFS_FAIL) return;
    puts("PASS missing profile and malformed response stay quiet\\n");
    recent_game = 1;
    recent_sort = REC_MAP;
    recent_scroll_y = 90;
    Recent_Index(1i, 4, 0);
    if (recent_visible != 2 || recent_order[0] != 2 || recent_order[1] != 0 || recent_scroll_y) return;
    recent_game = 2;
    recent_sort = REC_TIME;
    Recent_Index(1i, 4, 1);
    if (recent_visible != 2 || recent_order[0] != 1 || recent_order[1] != 3) return;
    recent_reverse = 1;
    recent_game = 0;
    Recent_Index(1i, 4, 0);
    if (recent_visible != 4 || recent_order[0] != 0 || recent_order[3] != 2) return;
    recent_sort = REC_DATE;
    Recent_Index(1i, 4, 0);
    if (recent_order[0] != 3 || recent_order[3] != 0 || asked != 10) return;
    puts("PASS page sort, filtering, stable ties and original row identity\\n");
};
'''


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--qcc', type=Path, required=True)
    ap.add_argument('--qcvm', type=Path, required=True)
    args = ap.parse_args()
    source = (CLIENT / 'cl_recent.qc').read_text()
    recent = source[:source.index('string() Recent_Error =')]
    recent += source[source.index('#define REC_DATE'):source.index('void(vector p, float w, float h, float ts, string title,')]
    profile = (CLIENT / 'cl_profile.qc').read_text()
    definitions = '\n'.join(re.findall(r'^#define (?:PFS_\w+|PF_DEADLINE) .*', profile, re.M))
    header = (CLIENT.parent / 'defs/sv_defs.qc').read_text()
    end = 'void end_sys_fields;'
    sysdefs = header[header.index('entity self;'):header.index(end) + len(end)]
    with tempfile.TemporaryDirectory(prefix='recent-test-') as tmp:
        folder = Path(tmp)
        (folder / 'progs.src').write_text('progs.dat\nunit.qc\n')
        (folder / 'unit.qc').write_text('#pragma target FTE\n' + sysdefs + '\n' + definitions + STUBS + recent + SCENARIO)
        for exe, extra in [(args.qcc, []), (args.qcvm, ['progs.dat'])]:
            result = subprocess.run([str(exe.resolve(strict=True)), *extra], cwd=tmp,
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=15)
            print(result.stdout, end='')
            result.check_returncode()
        if result.stdout.count('PASS ') != 4:
            raise SystemExit('history test did not reach all four checkpoints')


if __name__ == '__main__':
    main()
