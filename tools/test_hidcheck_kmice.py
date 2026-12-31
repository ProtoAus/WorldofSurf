#!/usr/bin/env python3
"""P3041: the `kmice` header line (the mice plugged into a Linux PC) is known, shown and changes no verdict."""
import os
import re
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rcptcheck
from test_hidcheck_stops import BADY, journal, read


class KernelMice(unittest.TestCase):
    def test_known_and_shown(self):
        for value in ("0003:046D:C08B", "0003:2341:8036,0005:046D:B034", "none", "?"):
            r = read(journal(header=["kmice " + value]))
            self.assertEqual(r.faults, [])
            self.assertEqual(r.info["mice_plugged_in"], value)
            self.assertFalse([n for n in r.notes if "unknown" in n], r.notes)

    def test_absent_says_nothing(self):
        self.assertNotIn("mice_plugged_in", read(journal()).info)

    def test_no_verdict_changes(self):
        for late in ([], [BADY]):
            a, b = [(re.sub(r"line \d+", "line N", repr((r.faults, r.notes))), rcptcheck.journal_word(r))       # one line further down
                    for r in (read(journal(late=late)), read(journal(header=["kmice 0003:046D:C08B"], late=late)))]
            self.assertEqual(a, b)


if __name__ == "__main__":
    unittest.main()
