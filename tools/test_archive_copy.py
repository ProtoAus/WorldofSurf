#!/usr/bin/env python3
"""Server VM test for the owner copy, using only generated recordings and a synthetic map."""
import argparse
import hashlib
from pathlib import Path

from test_tournament_server import run_fixture

# An independent byte oracle, including a dropped and a kept line longer than two reads.
HEADER = b'FTESURF-REC 4\ntickrate 66\nleg 0\n'
LONG = b'abcdefghij' * 500 + b'\n'
# The two bytes of é straddle the first read of this kept row.
BODY = b'row ' + b'abcdefghij' * 204 + b'123\xc3\xa9' + LONG
BODY += b'row abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijklmn\n' * 1600 + b'last'
DENSE = b'x\n' * 1500
SOURCE = HEADER + b'flags 2049\nclock sampled\nmovetickrate 0\nbegin\nmc ' + LONG + BODY
EXPECTED = HEADER + b'flags 1\nclock counted\nmovetickrate 66\nbegin\n' + BODY

HELPER = r'''
float archive_test_started;
void() TQ_TestFrame =
{
    local float fh, i, bad;
    local entity j;
    local string path, id, part, copy;
    local int size;
    if (archive_test_started || !zone_entsready || time < 0.2) return;
    archive_test_started = TRUE; bad = 0;
    path = "PATH120";
    id = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    copy = strzone(strcat(path, AR3_EXT));
    fh = fopen(path, FILE_WRITE);
    fputs(fh, "FTESURF-REC 4\ntickrate 66\nleg 0\nflags 2049\nclock sampled\nmovetickrate 0\nbegin\n");
    fputs(fh, "mc ");
    for (i = 0; i < 500; i += 1) fputs(fh, "abcdefghij");
    fputs(fh, "\nrow ");
    for (i = 0; i < 204; i += 1) fputs(fh, "abcdefghij");
    fputs(fh, "123\xc3\xa9");
    for (i = 0; i < 500; i += 1) fputs(fh, "abcdefghij");
    fputs(fh, "\n");
    for (i = 0; i < 1600; i += 1) fputs(fh, "row abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijklmn\n");
    fputs(fh, "last"); fclose(fh);
    fh = fopen(path, FS_FILE_READSTREAM); size = (int)FS_StreamSize(fh); fclose(fh);
    if (!FS_StreamFiles() || size < 100000i || !Ar3_WriteTodo(path, size, id))
    { print("TQ_TEST_FAIL fixture or todo\n"); localcmd("quit\n"); return; }
    if (strcmp(Archive_Digest(path), "SOURCE_HASH")) print("TQ_TEST_FAIL input bytes\n");
    Ar3_Queue(path); j = ar3_first;
    if (!Ar3_Open(j)) { print("TQ_TEST_FAIL open\n"); localcmd("quit\n"); return; }
    // Substitute a short part after all input has been consumed and all writes reported success.
    for (i = 0; i < 200; i += 1)
    {
        ar3_lines = 0;
        if (Ar3_Step(j)) break;
    }
    part = strzone(Ar3_Part(path));
    fclose(j.ar3_wfh - 1); j.ar3_wfh = 0;
    fh = fopen(part, FILE_WRITE); fputs(fh, "short\n"); fclose(fh);
    if (j.ar3_at != size || j.ar3_written < 100000i || fh < 0 || strcmp(Archive_Digest(part), "SHORT_HASH")) bad = 1;
    Ar3_End(j, TRUE);
    if (bad || FS_WritePathStatus(copy) || FS_WritePathStatus(Archive_SealPath(copy)) || FS_WritePathStatus(part))
        print("TQ_TEST_FAIL short output\n");
    else print("TQ_TEST_PASS short output rejected\n");
    strunzone(part);
    if (!Ar3_WriteTodo(path, size, id)) print("TQ_TEST_FAIL second todo\n");
    Ar3_Queue(path); Ar3_Frame();
    if (ar3_first == world || ar3_first.ar3_at < 48000i || ar3_first.ar3_at > FS_ARCHIVE_WORK)
        print("TQ_TEST_FAIL byte budget\n");
    else print(sprintf("TQ_TEST_PASS first frame %i bytes\n", ar3_first.ar3_at));
    for (i = 0; i < 10 && ar3_first != world; i += 1) Ar3_Frame();
    fh = fopen(copy, FS_FILE_READSTREAM);
    if (fh < 0) print("TQ_TEST_FAIL missing copy\n");
    else
    {
        size = (int)FS_StreamSize(fh); fclose(fh);
        if (strcmp(Archive_Digest(path), "SOURCE_HASH") || strcmp(Archive_Digest(copy), "COPY_HASH"))
            print("TQ_TEST_FAIL changed source or incorrect copy\n");
        else if (!Ar2_SealMatches(copy, size, id, "COPY_HASH")) print("TQ_TEST_FAIL seal\n");
        else print("TQ_TEST_PASS long path, exact source, copy and seal\n");
        // Exercise just the large-file metadata path with the same known bytes.
        fremove(Archive_SealPath(copy));
        if (strcmp(Archive_PendingPath("data/short.rec"), "data/short.rec.owner.pending") ||
            strcmp(Archive_SealPath("data/short.rec"), "data/short.rec.owner") ||
            !Ar2_WritePending(copy, size, id) || !Ar2_Pending(copy, size, id) ||
            !Ar2_Publish(copy, size, id, "COPY_HASH") || FS_WritePathStatus(Archive_PendingPath(copy)))
            print("TQ_TEST_FAIL pending or publish\n");
        else print("TQ_TEST_PASS pending to final\n");
    }
    strunzone(copy);
    // A byte budget alone must not allow tens of thousands of tiny records per frame.
    path = "PATH122";
    fh = fopen(path, FILE_WRITE);
    for (i = 0; i < 1500; i += 1) fputs(fh, "x\n");
    fclose(fh);
    if (!Ar3_WriteTodo(path, 3000i, id)) print("TQ_TEST_FAIL longest todo\n");
    Ar3_Queue(path); Ar3_Frame();
    if (ar3_first == world || ar3_first.ar3_at != 2048i) print("TQ_TEST_FAIL dense line cap\n");
    Ar3_Frame();
    copy = strzone(strcat(path, AR3_EXT));
    if (ar3_first != world || strcmp(Archive_Digest(copy), "DENSE_HASH") ||
        !Ar2_SealMatches(copy, 3000i, id, "DENSE_HASH") || FS_WritePathStatus(Ar3_TodoPath(path)) ||
        Ar3_WriteTodo("PATH123", 3000i, id)) print("TQ_TEST_FAIL dense resume or path limit\n");
    else print("TQ_TEST_PASS dense resume and path limit\n");
    strunzone(copy);
    print("TQ_TEST_RESULT PASS\n");
    localcmd("quit\n");
};
'''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for option in ('work-root', 'compiler', 'server'):
        parser.add_argument('--' + option, type=Path, required=True)
    args = parser.parse_args()
    args.mutant_no_score = False
    helper = HELPER
    for n in (120, 122, 123):
        path = 'data/fixture/'.ljust(n - 4, 'x') + '.rec'
        helper = helper.replace(f'PATH{n}', path)
    helper = helper.replace('DENSE_HASH', hashlib.sha256(DENSE).hexdigest())
    helper = helper.replace('SOURCE_HASH', hashlib.sha256(SOURCE).hexdigest())
    helper = helper.replace('COPY_HASH', hashlib.sha256(EXPECTED).hexdigest())
    helper = helper.replace('SHORT_HASH', hashlib.sha256(b'short\n').hexdigest())
    return run_fixture(args, helper=helper)


if __name__ == '__main__':
    raise SystemExit(main())
