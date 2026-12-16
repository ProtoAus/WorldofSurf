#!/usr/bin/env python3
"""P2397: exercise the actual history request lifecycle under standalone qclib.

No network or simulated clicks. Stub the clock, URI transport and JSON fields;
the code choosing whether and when to ask is cl_recent.qc from this checkout.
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
    if (asked != 4 || offset_seen != 12 || limit_seen != 12 || recent_req != 4) return;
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
};
'''


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--qcc', type=Path, required=True)
    ap.add_argument('--qcvm', type=Path, required=True)
    args = ap.parse_args()
    recent = (CLIENT / 'cl_recent.qc').read_text().split('string() Recent_Error =', 1)[0]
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
        if result.stdout.count('PASS ') != 3:
            raise SystemExit('history lifecycle did not reach all three checkpoints')


if __name__ == '__main__':
    main()
