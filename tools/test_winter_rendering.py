#!/usr/bin/env python3
"""P1315 small source/math controls, NOT native appearance/FPS acceptance."""
import math
import unittest
from pathlib import Path
from holiday_assets import convert_obj

ROOT = Path(__file__).resolve().parents[1]

class WinterRenderingTests(unittest.TestCase):
    def test_obj_outward_normals_keep_uv_but_reverse_iqm_front(self):
        obj = 'v 0 0 0\nv 1 0 0\nv 0 1 0\nvt 0 0\nvt 1 0\nvt 0 1\nvn 0 0 1\nf 1/1/1 2/2/1 3/3/1\n'
        v, t = convert_obj(obj, 1)
        self.assertEqual(t, [(0, 2, 1)])
        self.assertEqual(v[0][1], (0, 1))
        a, b, c = [v[i][0] for i in t[0]]
        d, e = [b[i]-a[i] for i in range(3)], [c[i]-a[i] for i in range(3)]
        cross = (d[1]*e[2]-d[2]*e[1], d[2]*e[0]-d[0]*e[2], d[0]*e[1]-d[1]*e[0])
        dot = sum(cross[i]*v[0][2][i] for i in range(3))
        self.assertLess(dot, 0) # old indices give positive: detector really distinguishes

    def test_geometry_lift_not_only_driver_depth_bias(self):
        qc=(ROOT/'src/client/cl_rampwear.qc').read_text()
        self.assertIn('rw_pos[t * 3 + j] + normalize(rw_nrm[t]) * rw_lift', qc)
        self.assertIn('"r_rampwear_lift", "0.03125"', qc)
        self.assertIn('rw_rad[s] = stof(argv(4)) + rw_lift;', qc)
        for n in [(0,0,1),(.8,0,.6),(0,-.6,.8)]:
            lifted=tuple(x*2 for x in n)
            self.assertAlmostEqual(sum(x*y for x,y in zip(n,lifted)), 2)

if __name__=='__main__': unittest.main()
