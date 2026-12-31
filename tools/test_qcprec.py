#!/usr/bin/env python3
"""P2286: tools/qcprec.py flags the three fteqcc-vs-C precedence shapes and nothing else in these cases."""
import os, sys, tempfile, unittest
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import qcprec

CASES = '''void() t =
{
	x = a && b;
	x += a || b;
	local float q = a && b;
	x = (a && b);
	y = f(a && b ? c : d);
	if (a || b && c) z();
	if (a && b || c) z();
	w = c ? a && b : d;
	s = sprintf("%s && %s", a, b);  // a && b || c ? d : e
	v = (a ||
	     b && c);
	u = (cancross || pose) ? s : 0;
};
'''

class T(unittest.TestCase):
    def test_cases(self):
        with tempfile.NamedTemporaryFile('w', suffix='.qc', delete=False) as f:
            f.write(CASES)
        try:
            got = [(ln, kind) for _, ln, kind, _ in qcprec.scan(f.name)]
        finally:
            os.unlink(f.name)
        self.assertEqual(got, [(3, 'T1'), (4, 'T1'), (7, 'T2'), (8, 'T3'), (13, 'T3')])

if __name__ == '__main__':
    unittest.main()
