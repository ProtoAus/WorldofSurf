"""Measure the bat/long-stick swing keys in src/shared/sh_defs.qc (P2457, P2464).

python3 tools/stick_curve.py [--plot out.png]

Prints the fastest turn of the shaft inside the contact window, which
STICK_RATE must exceed (sv_stick.qc sizes its sweep steps from it), the
closest the bat comes to the helmet, and the pose at a few ages. Mirrors
Stick_Key / Stick_Spline / Stick_Frame.
"""
import argparse
import math
import re
from pathlib import Path

SRC = Path(__file__).resolve().parents[1] / 'src/shared/sh_defs.qc'


def load():
    text = SRC.read_text()
    consts = {k: float(v) for k, v in re.findall(r'#define (STICK_\w+) ([\d.]+)', text)}
    body = text[text.index('Stick_Key ='):text.index('Stick_Spline =')]
    rows = re.findall(r'(?:else )?(if \(([^{]*)\)|else) \{ a = \[([^\]]+)\]; hand = \[([^\]]+)\]; body = \[([^\]]+)\]', body)
    assert len(rows) == 15, len(rows)

    def num(s):
        s = s.strip()
        if s in consts:
            return consts[s]
        if '+' in s:
            return sum(num(x) for x in s.split('+'))
        return float(s)
    # Stick_Key's if/else chain: (condition, [pitch, yaw, time], hand, body), first match wins.
    keys = [((cond or 'True').replace('&&', 'and').replace('||', 'or'),
             *([num(x) for x in part.split(',')] for part in row)) for _, cond, *row in rows]
    return consts, keys


def last(consts):
    return int(consts['STICK_KEYS'])


def key(keys, consts, k, alt):
    for cond, *values in keys:
        if eval(cond.replace('STICK_KEYS', str(last(consts))), {}, {'k': k, 'alt': alt}):
            a, hand, body = (list(v) for v in values)
            break
    if k >= last(consts):
        a[2] = consts['STICK_SWING']
    if alt and 0 < k < last(consts):
        a[1] = 720 - a[1]
        hand[1] = -hand[1]
        body[0] = -body[0]
    if (alt and k <= 0) or (not alt and k >= last(consts)):
        a[1] += 360
    return a, hand, body


def spline(a, b, c, d, t, td, s):
    h = t[2] - t[1]
    m1 = [(cc - aa) * (h / (t[2] - t[0])) for aa, cc in zip(a, c)]
    m2 = [(dd - bb) * (h / (td - t[1])) for bb, dd in zip(b, d)]
    s2, s3 = s * s, s * s * s
    return [bb * (2 * s3 - 3 * s2 + 1) + p * (s3 - 2 * s2 + s) + cc * (3 * s2 - 2 * s3) + q * (s3 - s2)
            for bb, p, cc, q in zip(b, m1, c, m2)]


def frame(consts, keys, age, alt, pitch=0.0):
    age = min(max(age, 0), consts['STICK_SWING'])
    k = 0
    while k < last(consts) - 1 and age > key(keys, consts, k + 1, alt)[0][2]:
        k += 1
    p1 = key(keys, consts, k, alt)
    p2 = key(keys, consts, k + 1, alt)
    if k > 0:
        p0 = key(keys, consts, k - 1, alt)
    else:
        p0 = tuple(list(v) for v in p2)
        p0[0][2] = 2 * p1[0][2] - p2[0][2]
    if k < last(consts) - 1:
        p3 = key(keys, consts, k + 2, alt)
    else:
        p3 = tuple(list(v) for v in p1)
        p3[0][2] = 2 * p2[0][2] - p1[0][2]
    t = [p0[0][2], p1[0][2], p2[0][2]]
    s = (age - t[1]) / (t[2] - t[1])
    out = [spline(p0[i], p1[i], p2[i], p3[i], t, p3[0][2], s) for i in range(3)]
    angle, hand, body = out
    aim = min(max(body[2], 0), 1)
    # Stick_Tip: the swing's plane, and STICK_TIPHAND of the hands, tip with the view.
    d = tip(shaft(angle), aim * pitch)
    hand = tip(hand, aim * pitch * consts['STICK_TIPHAND'])
    return [math.degrees(-math.asin(max(-1, min(1, d[2])))), math.degrees(math.atan2(d[1], d[0]))], hand, body


def shaft(angle):
    p, y = math.radians(angle[0]), math.radians(angle[1])
    return [math.cos(p) * math.cos(y), math.cos(p) * math.sin(y), -math.sin(p)]


def tip(v, p):
    p = math.radians(p)
    return [v[0] * math.cos(p) + v[2] * math.sin(p), v[1], v[2] * math.cos(p) - v[0] * math.sin(p)]


# Ragdoll Man in model units (tools/ragman.py), feet at 0: the grip is the hand key + 45 up (RM_SwingGrip at standing
# height), the helmet a 6.9 ball 7.5 over the neck, which sits 19 along the spine from 36 up. The spine leans with the
# swing's load and 0.18 of the view's pitch, the neck 0.54 more (RM_LivePose). Bat radii follow Stick_Draw. The arm IK can
# move the grip, so keep a margin.
def gap(consts, keys, age, alt, length, pitch=0.0):
    angle, hand, body = frame(consts, keys, age, alt, pitch)
    grip = [hand[0], hand[1], hand[2] + 45]
    d = shaft(angle)
    lean = math.radians(2 + 9 * body[1] + 0.18 * pitch)
    nod = lean + math.radians(0.54 * pitch)
    head = [19 * math.sin(lean) + 7.5 * math.sin(nod), 0, 36 + 19 * math.cos(lean) + 7.5 * math.cos(nod)]
    best, t = 1e9, -7.0
    while t <= length - consts['STICK_HAND']:
        radius = 1.65
        if length == 58:
            radius = 2.4 if t < -5 else 1.65 + 1.73 * min(1, max(0, (t - 14) / 8))
        p = [g + x * t for g, x in zip(grip, d)]
        best = min(best, math.dist(p, head) - 6.9 - radius)
        t += 0.5
    return best


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--plot', type=Path)
    args = parser.parse_args()
    consts, keys = load()
    lo, hi = consts['STICK_WINDUP'], consts['STICK_WINDUP'] + consts['STICK_DRIVE']
    worst = 0.0
    dt = 1 / 2000
    for alt in (0, 1):
        for pitch in (-58, 0, 58):
            age = lo
            while age < hi:
                a = shaft(frame(consts, keys, age, alt, pitch)[0])
                b = shaft(frame(consts, keys, age + dt, alt, pitch)[0])
                turn = math.degrees(math.acos(max(-1, min(1, sum(x * y for x, y in zip(a, b)))))) / dt
                worst = max(worst, turn)
                age += dt
    print(f'window {lo:.3f}-{hi:.3f} s; fastest shaft turn {worst:.0f} deg/s; STICK_RATE {consts["STICK_RATE"]:.0f}')
    assert worst < consts['STICK_RATE'], 'raise STICK_RATE'
    tight = 9.0
    for length in (58, 96):
        for pitch in (-58, -30, 0, 30, 58):
            low = min((gap(consts, keys, i / 150, alt, length, pitch), i / 150, alt)
                      for alt in (0, 1) for i in range(int(consts['STICK_SWING'] * 150) + 1))
            print(f'length {length} view pitch {pitch:3d}: closest to the helmet {low[0]:.1f} at {low[1]:.3f} s, alt {low[2]}')
            tight = min(tight, low[0])
    assert tight > 0.8, 'the bat passes through the helmet'
    for alt in (0, 1):
        for age in (0, 0.08, 0.14, lo, 0.25, hi, 0.4, 0.48, 0.6, consts['STICK_SWING']):
            angle, hand, body = frame(consts, keys, age, alt)
            print(f'alt {alt} age {age:.2f}: pitch {angle[0]:6.1f} yaw {angle[1]:7.1f} '
                  f'hand {hand[0]:5.1f} {hand[1]:5.1f} {hand[2]:5.1f} turn {body[0]:6.1f} load {body[1]:.2f} aim {body[2]:.2f}')
    if args.plot:
        from PIL import Image, ImageDraw
        size = 360
        img = Image.new('RGB', (size * 2, size * 2), 'white')
        draw = ImageDraw.Draw(img)
        length = (58 - consts['STICK_HAND'])
        for alt in (0, 1):
            for view in (0, 1):
                ox, oy = size * view + size // 2, size * alt + size // 2
                steps = 72
                for i in range(steps + 1):
                    age = consts['STICK_SWING'] * i / steps
                    angle, hand, _ = frame(consts, keys, age, alt)
                    d = shaft(angle)
                    tip = [h + length * x for h, x in zip(hand, d)]
                    # view 0: from above (forward up the page); view 1: from the batter's right.
                    if view == 0:
                        p, q = (ox - 3 * hand[1], oy - 3 * hand[0]), (ox - 3 * tip[1], oy - 3 * tip[0])
                    else:
                        p, q = (ox + 3 * hand[0], oy - 3 * hand[2]), (ox + 3 * tip[0], oy - 3 * tip[2])
                    window = lo <= age <= hi
                    colour = (200, 30, 20) if window else (int(255 * i / steps), 90, 255 - int(255 * i / steps))
                    draw.line([p, q], fill=colour, width=2 if window else 1)
                draw.text((ox - size // 2 + 6, oy - size // 2 + 6), ('right click' if alt else 'left click') +
                          (' / from the side' if view else ' / from above'), fill='black')
        img.save(args.plot)


if __name__ == '__main__':
    main()
