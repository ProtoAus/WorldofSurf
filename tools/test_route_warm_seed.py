import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from check_route_warm_seed import MAX_BYTES, MAX_ENTRIES, check_seed

HEADER = b'glslwarm 1 400 1 2 4'
SEED = HEADER + b'\n2 sample/main\n20 sample/main\n2 sample/other#LIGHT\n'


class RouteWarmSeedTests(unittest.TestCase):
    def test_accept_exact_reference_and_distinct_variants(self):
        self.assertEqual(check_seed(SEED, HEADER), 3)
        self.assertEqual(check_seed(SEED), 3)

    def test_reject_bad_format(self):
        for bad in (
            SEED.replace(b'glslwarm 1', b'glslwarm 9'),
            SEED + b'2 sample/main\n',
            SEED + b'0 sample/base\n',
            SEED + b'02 sample/leading-zero\n',
            SEED + b'100000000 sample/oversize-mask\n',
            SEED + b'2 sample/bad\0name\n',
            SEED + b'2 sample/non-ascii\xff\n',
            SEED + b'2 program with spaces\n',
            SEED + b'2 ' + b'x' * 512 + b'\n',
            SEED[:-1],
            SEED + b'2 ' + b'x' * MAX_BYTES + b'\n',
            HEADER + b'\n',
            HEADER + b'\n' + b''.join(f'2 sample/{i}\n'.encode() for i in range(MAX_ENTRIES+1)),
        ):
            with self.subTest(data=bad[:80]), self.assertRaises(ValueError):
                check_seed(bad)
        with self.assertRaisesRegex(ValueError, 'ABI'):
            check_seed(SEED, HEADER + b' 8')

    def test_cli_exit_status(self):
        script = Path(__file__).with_name('check_route_warm_seed.py')
        with tempfile.TemporaryDirectory() as temp:
            seed = Path(temp) / 'seed.txt'
            reference = Path(temp) / 'reference.txt'
            reference.write_bytes(HEADER+b'\n')
            cmd = [sys.executable, '-B', str(script), str(seed), '--reference', str(reference)]
            seed.write_bytes(SEED)
            result = subprocess.run(cmd, capture_output=True, text=True, check=True)
            self.assertIn('3 canonical entries', result.stdout)
            seed.write_bytes(SEED + b'2 sample/main\n')
            result = subprocess.run(cmd, capture_output=True, text=True)
            self.assertEqual(result.returncode, 1)
            self.assertIn('duplicate', result.stderr)


if __name__ == '__main__':
    unittest.main()
