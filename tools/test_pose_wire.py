#!/usr/bin/env python3
"""Avatar header contract and minimized packet tails from two 0.1.89 reports.

This checks wire alignment, not a full client session. The captures start at
svc_csqcentities, after unrelated QW services. Its two-byte zero terminator
belongs to the engine and is not part of the QuakeC pose payload.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
SHARED, SERVER, CLIENT, QP = (
    (ROOT / name).read_text(encoding='utf-8') for name in (
        'src/shared/sh_defs.qc', 'src/server/sv_pose.qc', 'src/client/cl_body.qc',
        'src/client/cl_quakeplayer.qc',
    )
)


def defines(text):
    return {name: int(n) for name, n in re.findall(r'^#define\s+(\w+)\s+(\d+)\b', text, re.M)}


SH = defines(SHARED)
# Retain the reported payload bytes; no identity, map name or zone data needed.
CAPTURES = (
    bytes.fromhex('4c ca 00 21 bd 14 08 11 f2 26 de 07 68 03 06 c3 25 96 ee 80 28 00 00'),
    bytes.fromhex('4c cc 00 21 d9 05 14 06 f2 d5 d6 07 52 03 06 f0 28 c5 ee 80 10 00 00'),
)


def read_avatar(tail, shot_bit):
    if tail[0] != 76 or not int.from_bytes(tail[1:3], 'little'):
        raise ValueError('not an unsized avatar update')
    flags = tail[3]
    cursor = 4
    for bit, size in ((2, 8), (1, 17), (4, 15), (8, 4), (16, 40), (shot_bit, 2)):
        if flags & bit:
            cursor += size
    if tail[cursor:cursor + 2] != b'\0\0':
        raise ValueError('missing entity-stream terminator')
    return tail[cursor + 2:]


class PoseWire(unittest.TestCase):
    def test_shared_values_and_legacy_payloads(self):
        self.assertEqual((SH['PB_RAMP'], SH['PB_SHOT'], SH['ENTWIRE_TYPED']), (32, 64, 128))
        for bit, val in [('PB_POSE', 1), ('PB_LOOK', 2), ('PB_SPEC', 4), ('PB_RUN', 8), ('PB_STATE', 16)]:
            self.assertEqual(defines(SERVER)[bit], val)
            self.assertEqual(defines(CLIENT)[bit], val)
        for text in (CLIENT, SERVER):
            self.assertNotIn('PB_SHOT', defines(text))
            self.assertNotIn('PB_RAMP', defines(text))

    def test_compatibility_gates_source(self):
        send = SERVER.split('float(entity to, float sf) Pose_Send =', 1)[1]
        head = send.split('WriteByte(MSG_ENTITY, f);', 1)[0]
        self.assertIn('f = sf & (PB_POSE | PB_LOOK);', head)
        self.assertIn('infokey(to, "_qmd5v2")', head)
        # Both gates must hold: the reader understands the event AND this
        # viewer has a corresponding player model (including forced models).
        self.assertRegex(re.sub(r'//[^\n]*', '', head),
                         r'if \(reader == "1"\)\s*'
                         r'if \(\(self\.pb_lk1_y & PBL_QUAKE\) \|\| infokey\(to, "_qall"\) == "1"\)\s*'
                         r'f = f \| PB_SHOT;')
        self.assertIn('(reader == "0" || reader == "1") && (f & PB_POSE) && (self.pb_qf_x & PBR_RAMP)', head)
        self.assertRegex(send, r'if \(f & PB_SHOT\)\s*\{\s*WriteByte\(MSG_ENTITY, self.pb_wev\);\s*WriteByte\(MSG_ENTITY, self.pb_wep\);')
        self.assertRegex(CLIENT, r'if \(f & PB_SHOT\)\s*\{[^}]+wire = readbyte\(\);\s*weapon = readbyte\(\);')
        self.assertIn('Body_ReadPose(self, f & PB_SPEC, f & PB_RUN, f & PB_RAMP);', CLIENT)
        self.assertIn('setlocaluserinfo(0, "_qmd5", "0");', QP)
        self.assertIn('setlocaluserinfo(0, "_qmd5v2", want ? "1" : "0");', QP)

    def test_reported_ramp_only_packets(self):
        for tail in CAPTURES:
            self.assertEqual(tail[3], 0x21)  # POSE | RAMP
            with self.assertRaisesRegex(ValueError, 'terminator'):
                read_avatar(tail, shot_bit=32)  # 0.1.89 consumes the terminator as a shot
            self.assertEqual(read_avatar(tail, shot_bit=SH['PB_SHOT']), b'')
            # Fixed server withholds the ambiguous bit from old or unknown readers.
            legacy = tail[:3] + bytes((tail[3] & ~SH['PB_RAMP'],)) + tail[4:]
            self.assertEqual(read_avatar(legacy, shot_bit=32), b'')

    def test_ramp_and_shot_are_independent(self):
        for tail in CAPTURES:
            for keep_ramp in (False, True):
                flag = 1 | SH['PB_SHOT'] | (SH['PB_RAMP'] if keep_ramp else 0)
                # A following svc_nop must remain for the engine to consume.
                fired = tail[:3] + bytes((flag,)) + tail[4:-2] + b'\x07\x02\x00\x00\x01'
                self.assertEqual(read_avatar(fired, SH['PB_SHOT']), b'\x01')


if __name__ == '__main__':
    unittest.main()
