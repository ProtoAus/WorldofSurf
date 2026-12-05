#!/usr/bin/env python3
"""P2152: a journal fault found before a later reader error stands; digit fields read ASCII decimal only.

Synthetic journals from test_hidcheck's builder (synth 0, never written to data/)."""
import os
import sys
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import hidcheck
import rcptcheck
import test_hidcheck as th

BADY = "y 0 x 1"                  # a malformed body record: faulted, and the read goes on to the identity
FOUND = "'y' counts are not non-negative"
HOOKHEAD = ("modules 0", "hookscan 1")


def journal(header=(), late=()):
    j = th.Journal(kbdobserve=1)
    yaw = 0.0
    for i in range(20):
        dx = (i % 5) - 2
        j.frame(3000 + i)
        if dx:
            j.mouse(dx, 0)
        yaw += j.k * dx
        j.view(dx, 0, 10.0, yaw)
    lines = j.end().splitlines()
    begin = lines.index("begin")
    lines[begin:begin] = list(header)
    endat = max(i for i, line in enumerate(lines) if line.startswith("end "))
    lines[endat:endat] = list(late)
    return ("\n".join(lines) + "\n").encode("utf-8")


def read(data):
    return hidcheck.check_hid("p2152.hid", data=data)


class FaultStands(unittest.TestCase):
    def test_control_the_fault_is_an_ordinary_finding(self):
        r = read(journal(late=[BADY]))
        self.assertTrue(any(FOUND in f for f in r.faults), r.faults)
        self.assertEqual(rcptcheck.journal_word(r), "FAULT")
        self.assertNotIn("stopped_early", r.info)

    def test_control_a_clean_journal_reads_clean(self):
        r = read(journal())
        self.assertEqual(r.faults, [])
        self.assertTrue(r.info.get("identity", "").startswith("exact"), r.info.get("identity"))

    def test_a_later_error_keeps_the_fault(self):
        both = [BADY, "y 0 0 x"]                            # two faults, so keeping only the first is caught
        whole = read(journal(late=both))
        self.assertEqual(len(whole.faults), 2, whole.faults)
        with mock.patch.object(hidcheck, "check_identity", side_effect=RuntimeError("late")) as late:
            r = read(journal(late=both))
        self.assertTrue(late.called)                       # the error really came after the header
        self.assertEqual(r.faults, whole.faults)
        kept = r.notes[:-1]                                 # the notes found before the error, then the stop note
        self.assertTrue(kept and kept == whole.notes[:len(kept)], (kept, whole.notes))
        self.assertEqual(rcptcheck.journal_word(r), "FAULT")
        self.assertEqual(r.info, {"stopped_early": "RuntimeError",    # no partial measurement survives
                                  "identity": "not judged: the journal check stopped early (RuntimeError)"})
        self.assertTrue(any("stopped early (RuntimeError)" in n for n in r.notes), r.notes)
        snap = rcptcheck.journal_snapshot(r.info, input_complete=False)
        self.assertFalse(snap.get("metrics"), snap)

    def test_no_fault_found_still_raises(self):
        with mock.patch.object(hidcheck, "check_identity", side_effect=RuntimeError("late")):
            with self.assertRaises(RuntimeError):
                read(journal())

    def test_an_interrupt_is_not_caught(self):
        with mock.patch.object(hidcheck, "check_identity", side_effect=KeyboardInterrupt):
            with self.assertRaises(KeyboardInterrupt):
                read(journal(late=[BADY]))

    def test_an_io_error_still_raises(self):
        with mock.patch.object(hidcheck, "check_identity", side_effect=OSError("disk")):
            with self.assertRaises(OSError):
                read(journal(late=[BADY]))


class NativeCounts(unittest.TestCase):
    """Counts the engine writes as 32-bit %i/%u are read in that range, so no sum can pass int()'s 4300-digit limit."""
    HUGE = "9" * 4300

    def test_control_the_largest_unsigned_count_is_accepted(self):
        r = read(journal(late=["y 0 4294967295 0"]))
        self.assertFalse(any("'y' counts" in f for f in r.faults), r.faults)

    def test_counts_past_32_bits_are_faults_not_errors(self):
        y32 = "'y' counts are not non-negative 32-bit numbers"
        for line, needle in (("y 0 4294967296 0", y32), ("y 0 0 %s" % self.HUGE, y32),
                             ("o 0 %s" % self.HUGE, "'o' counts are not non-negative 32-bit numbers"),
                             ("kd 0 %s" % self.HUGE, "'kd' count is not a non-negative 32-bit number"),
                             ("p 0 2147483648 0 0", "'p' touchpad has a negative delta, a non-numeric count or one past 2147483647"),
                             ("p 0 0 %s 0" % self.HUGE, "'p' touchpad_digitizer_reports has a negative delta")):
            r = read(journal(late=[line, line]))
            self.assertNotIn("stopped_early", r.info, line[:12])
            self.assertTrue(any(needle in f for f in r.faults), (line[:12], r.faults))

    def test_a_late_identity_fault_survives_huge_counts(self):
        def turned(late):
            j = th.Journal(kbdobserve=1)
            yaw = 0.0
            for i in range(20):
                j.frame(3000 + i)
                j.mouse(5, 0)
                yaw += j.k * (5 if i < 15 else 7)          # the angle outruns the counts on the last 5 frames
                j.view(5, 0, 10.0, yaw)
            lines = j.end().splitlines()
            endat = max(i for i, line in enumerate(lines) if line.startswith("end "))
            lines[endat:endat] = late
            return ("\n".join(lines) + "\n").encode("utf-8")
        control = read(turned([]))
        self.assertTrue(any("YAW IDENTITY BROKEN" in f for f in control.faults), control.faults)
        for late in (["kd 0 " + self.HUGE] * 2, ["y 0 %s 0" % self.HUGE] * 2,
                     ["keytimes " + " ".join([self.HUGE] * 17)]):
            r = read(turned(late))
            self.assertEqual(rcptcheck.journal_word(r), "FAULT", late[0][:12])
            self.assertNotIn("stopped_early", r.info, late[0][:12])

    def test_keytimes_out_of_range_is_skipped(self):
        r = read(journal(late=["keytimes " + " ".join(["4294967296"] * 17)]))
        self.assertTrue(any("malformed keytimes line" in n for n in r.notes), r.notes)


class AsciiDigits(unittest.TestCase):
    def test_digit_field_bounds(self):
        self.assertTrue(hidcheck._digits("1" * 20))
        for bad in ("1" * 21, "", "-1", "+1", "1_0", " 1", "²", "٣", "１"):
            self.assertFalse(hidcheck._digits(bad), repr(bad))

    def hook(self, count):
        return read(journal(list(HOOKHEAD), late=[BADY, "hook dll xinput1_4 game xinput1_4.dll " + count,
                                                 "hooks 1 5853600 47 2400 1 128 0 1 0 0"]))

    def test_control_an_ascii_hop_count_is_listed(self):
        r = self.hook("1")
        self.assertIn("hook[0]", r.info)
        self.assertFalse(any("malformed hook line" in n for n in r.notes), r.notes)

    def test_superscript_count_is_a_malformed_line_not_an_error(self):
        r = self.hook("²")                             # isdigit() is True, int() raises
        self.assertTrue(any(FOUND in f for f in r.faults), r.faults)
        self.assertNotIn("stopped_early", r.info)
        self.assertTrue(any("malformed hook line" in n for n in r.notes), r.notes)

    def test_a_count_past_the_int_digit_limit_is_malformed(self):
        r = self.hook("9" * 4400)                           # int() raises past 4300 digits
        self.assertNotIn("stopped_early", r.info)
        self.assertTrue(any("malformed hook line" in n for n in r.notes), r.notes)

    def test_other_script_digits_are_not_a_number(self):
        r = self.hook("٣")                             # int() reads ARABIC-INDIC THREE as 3
        self.assertNotIn("hook[0]", r.info)
        self.assertTrue(any("malformed hook line" in n for n in r.notes), r.notes)

    def test_an_alias_id_alone_turns_a_clean_journal_fault(self):
        self.assertEqual(rcptcheck.journal_word(read(journal(late=['devmap touchpad 7 "pad"']))), "OK")
        for did in ("１", "01", "9" * 4400):
            r = read(journal(late=['devmap touchpad %s "pad"' % did]))
            self.assertEqual(rcptcheck.journal_word(r), "FAULT", did[:8])
            bad = [f for f in r.faults if "'devmap' id" in f]
            self.assertEqual(len(bad), 1, r.faults)
            self.assertLess(len(bad[0]), 140, len(bad[0]))      # the id is cut, not copied whole

    def test_control_engine_device_ids_are_read(self):
        for did in ("7", "0", "4294967295", "-", "unset"):
            r = read(journal(late=[BADY, 'devmap touchpad %s "pad"' % did]))
            self.assertTrue(any(FOUND in f for f in r.faults), (did, r.faults))
            self.assertFalse(any("'devmap' id" in f for f in r.faults), (did, r.faults))
            self.assertNotIn("stopped_early", r.info)

    def test_touchpad_ids(self):
        for did in ("²", "٣", "١", "１", "9" * 4400, "1" * 21, "0" * 21 + "1", "01", "4294967296", "+1"):
            r = read(journal(late=[BADY, 'devmap touchpad %s "pad"' % did]))
            self.assertTrue(any(FOUND in f for f in r.faults), (did[:8], r.faults))
            self.assertTrue(any("'devmap' id" in f for f in r.faults), (did[:8], r.faults))
            self.assertNotIn("stopped_early", r.info)

    def test_pointer_and_joy_ids_with_key_events(self):
        # A key press and release on devid 3: the pointer/joy id sets are built only when keys carry devids.
        def keyed(late):
            d = journal(late=late).decode().split("\n")
            f = next(i for i, line in enumerate(d) if line.startswith("f "))
            d[f + 1:f + 1] = ["+ 0 3 30 0", "- 0 3 30 1"]
            e = next(i for i, line in enumerate(d) if line.startswith("end "))
            t = d[e].split(" ")
            t[3] = str(int(t[3]) + 2)
            d[e] = " ".join(t)
            return "\n".join(d).encode("utf-8")
        control = read(keyed(['devmap mouse 3 "m"']))
        self.assertFalse(any("'devmap' id" in f for f in control.faults), control.faults)
        for late in (['devmap mouse ² "m"'], ['devmap joy ² "j"'], ['devmap mouse ٣ "m"']):
            r = read(keyed(late))
            self.assertTrue(any("'devmap' id" in f for f in r.faults), (late, r.faults))
            self.assertNotIn("stopped_early", r.info)


if __name__ == "__main__":
    unittest.main(verbosity=2)
