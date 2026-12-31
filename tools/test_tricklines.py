"""Inspect local, operator-owned Trick Surf practice output. Never uploads or changes data.

Run without arguments for synthetic checks. Supply a single trick's folder to
check the leaderboard, fastest trace and any personal recordings in that folder.
"""
from pathlib import Path
import hashlib
import math
import struct
import sys
import unittest


def require(ok, message):
    if not ok:
        raise ValueError(message)


def payload(data):
    body = data[:-64]
    require(hashlib.sha256(body).hexdigest().encode() == data[-64:].lower(), 'checksum')
    return body


def trace(data, trick):
    body = payload(data)
    require(len(body) >= 120 and len(body) % 40 == 0, 'bad length')
    route, count, ms, name = struct.unpack_from('<3f28s', body)
    require(route == trick and count == len(body)//40 - 1 and count <= 4096, 'header')
    require(name[0] and not any(name[24:]), 'name')
    rows = list(struct.iter_unpack('<10f', body[40:]))
    require(rows[0][0] == 0 and rows[-1][0] == ms, 'wrong endpoints')
    last = -1
    step = 1
    for row in rows:
        require(all(math.isfinite(x) for x in row), 'nonfinite')
        require(last < row[0] < 16777215 and row[0].is_integer(), 'time')
        require(step <= row[7] <= 9999 and row[7].is_integer(), 'gate')
        require(row[6] in (0, 1) and row[8] in (0, 1) and row[9] == 0, 'flags')
        require(max(map(abs, row[1:4])) <= 131072, 'position')
        require(max(map(abs, row[4:6])) <= 360, 'angles')
        last, step = row[0], row[7]
    return ms, rows


def inspect(path):
    trick = int(path.name)
    board = list(struct.iter_unpack('<4f36s28s', payload((path / 'board.bin').read_bytes())))
    require(0 < len(board) <= 256 and len({b[4] for b in board}) == len(board), 'board size or duplicate')
    require(all(0 < b[0] < 1e9 and b[0].is_integer() and 0 <= b[1] < 1e9
                and 1 <= b[2] <= 16777215 and b[2].is_integer() and b[3] == trick
                and b[4][0] and not any(b[4][32:]) and b[5][0] and not any(b[5][24:])
                for b in board), 'board row')
    ms, rows = trace((path / 'best.bin').read_bytes(), trick)
    require(ms == min(b[0] for b in board), 'fastest differs from first place')
    personal = 0
    for item in path.glob('*.bin'):
        if item.name not in ('best.bin', 'board.bin'):
            require(trace(item.read_bytes(), trick)[0] >= ms, 'personal faster than leader')
            personal += 1
    print(f'{trick}: {len(board)} board rows, {personal} PB traces, {len(rows)} leader poses, {ms:.0f} ms')


class TestLines(unittest.TestCase):
    def make(self, end=240, cut=1, step=2):
        raw = struct.pack('<3f28s', 123, 2, end, b'Runner')
        raw += struct.pack('<10f', 0, 1, 2, 3, 0, 350, 0, 1, 0, 0)
        raw += struct.pack('<10f', end, 5000, 0, 7, -80, 10, 1, step, cut, 0)
        return raw + hashlib.sha256(raw).hexdigest().encode()

    def test_break_and_duck_survive(self):
        ms, rows = trace(self.make(), 123)
        self.assertEqual((ms, rows[-1][6:9]), (240, (1, 2, 1)))

    def test_reject(self):
        for blob in (self.make(end=0), self.make(end=float('nan')), self.make(cut=2),
                     self.make(step=0), self.make()[:-1], self.make()[1:]):
            with self.assertRaises(ValueError):
                trace(blob, 123)
        with self.assertRaises(ValueError):
            trace(self.make(), 456)


if __name__ == '__main__':
    if len(sys.argv) == 1:
        unittest.main()
    else:
        for directory in sys.argv[1:]:
            inspect(Path(directory))
