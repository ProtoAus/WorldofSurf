#!/usr/bin/env python3
"""Source checkout only: the lobby owner archive and public replay must drop the same records."""
import re
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "surfd"))
import recpublic  # noqa: E402


class ArchiveDropTest(unittest.TestCase):
    def test_ar3_drop_matches_recpublic(self):
        source = (ROOT / "src/server/sv_archive_stream.qc").read_text(encoding="utf-8")
        source = re.sub(r"//[^\n]*|/\*.*?\*/", "", source, flags=re.S)
        body, = re.findall(r"\bAr3_Drop\s*=\s*\{([^{}]*)\}\s*;", source)
        # Check every statement: a second return for the same initial would be unreachable.
        statements = [s.strip() for s in body.split(";") if s.strip()]
        self.assertRegex(statements[0], r"^local\s+float\s+c$")
        self.assertRegex(statements[1], r"^c\s*=\s*str2chr\(\s*k\s*,\s*0\s*\)$")
        self.assertRegex(statements[-1], r"^return\s+FALSE$")
        initials, keys = set(), set()
        for statement in statements[2:-1]:
            branch = re.fullmatch(r"if\s*\(\s*c\s*==\s*(\d+)\s*\)\s*return\s*(.+)", statement, re.S)
            self.assertIsNotNone(branch, statement)
            initial, expr = int(branch[1]), branch[2]
            self.assertNotIn(initial, initials)
            initials.add(initial)
            if expr.startswith("(") and expr.endswith(")"):
                expr = expr[1:-1]
            for term in expr.split("||"):
                match = re.fullmatch(r'!\s*strcmp\(\s*k\s*,\s*"(\w+)"\s*\)', term.strip())
                self.assertIsNotNone(match, term)
                key = match[1].encode("ascii")
                self.assertEqual(initial, key[0], key)
                keys.add(key)
        self.assertSetEqual(keys, recpublic.DROP)


if __name__ == "__main__":
    unittest.main()
