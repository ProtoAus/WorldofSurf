#!/usr/bin/env python3
"""Build the original Ragdoll Man IQM and its three paint jobs. Python 3 + Pillow.

No game files are inputs. Work in standing hull units, feet at 0, looking +X.
The common player renderer adds 24 to the origin. Subtract it on export only.
"""
import argparse
from io import BytesIO
from math import acos, atan2, cos, degrees, hypot, radians, sin, sqrt
from pathlib import Path
from struct import pack, pack_into

from PIL import Image, ImageDraw

OUT = Path(__file__).resolve().parents[1] / 'ftesurf/models/ragman'
SKINS = ('breaker', 'pulse', 'impact')
# Skin index = paint + 3 * reaction. No extra surface, entity or bone for the visor.
FACES = ('', '_zap', '_out', '_lid', '_blink')
# Each paint is RGB plus the weights of the player's Body and Belt. The player
# renderer swaps colours, so Body is _shirt (not _pants as on the stock hull).
INK, STEEL, MILK, BODY, BELT, SHADE, GLASS, LIGHT, BIB, BACK, FACE, STRIPE, PIN, CLIP, EAR, SOCKET = range(16)
PAINT = [(12, 19, 32, 0, 0), (52, 66, 84, 0, 0), (231, 243, 249, 0, 0),
         (8, 10, 14, 241, 0), (9, 10, 15, 0, 240), (7, 9, 14, 142, 0),
         (8, 12, 25, 0, 0), (155, 249, 255, 0, 0)]


def paint(style, reaction):
    atlas = Image.new('L', (256, 256))
    for cell in range(16):
        tile = Image.new('L', (64, 64), cell if cell < 8 else BODY)
        d = ImageDraw.Draw(tile)
        if cell == FACE:
            d.rectangle((0, 0, 63, 63), GLASS)
            d.polygon([(0, 0), (52, 0), (17, 9), (0, 17)], STEEL)
            d.line((6, 57, 57, 57), STEEL, 3)
            if reaction == '_out':
                for x in (18, 45):
                    d.line((x-8, 19, x+8, 44), MILK, 6)
                    d.line((x+8, 19, x-8, 44), MILK, 6)
            elif reaction == '_zap':
                # A broken oscilloscope trace, never a pair of lit pupils.
                d.line([(4, 34), (14, 34), (22, 17), (30, 47),
                        (41, 18), (51, 34), (59, 34)], LIGHT, 6, joint='curve')
                d.line((6, 21, 13, 21), MILK, 3)
                d.line((43, 45, 56, 45), MILK, 3)
            else:
                # 9.25 by 6.5 visor: compensate for the wider projection.
                for x in (19, 44):
                    if reaction == '_blink':
                        d.rounded_rectangle((x-8, 31, x+8, 33), 1, LIGHT)
                    elif reaction == '_lid':
                        d.ellipse((x-8, 25, x+8, 38), LIGHT)
                        d.ellipse((x-5, 27, x-1, 30), MILK)
                    else:
                        d.ellipse((x-8, 20, x+8, 43), LIGHT)
                        d.ellipse((x-5, 23, x-1, 29), MILK)
        elif cell in (BIB, BACK):
            d.polygon([(0, 0), (64, 0), (64, 8), (32, 23), (0, 8)], SHADE)
            d.line([(0, 7), (32, 21), (63, 7)], BELT, 5)
            if cell == BACK:
                d.rounded_rectangle((14, 17, 49, 54), 9, INK)
                for y in (24, 32, 40):
                    d.polygon([(21, y), (44, y), (41, y+4), (18, y+4)], BELT if y == 24 else MILK)
            elif style == 'breaker':
                d.ellipse((12, 14, 51, 56), INK)
                d.polygon([(12, 44), (22, 38), (29, 25), (39, 22), (45, 28), (35, 28),
                           (31, 34), (35, 39), (49, 37), (39, 46), (26, 44), (19, 47)], MILK)
                d.polygon([(16, 49), (26, 46), (39, 49), (46, 45), (40, 52), (25, 53)], BELT)
            elif style == 'pulse':
                d.polygon([(36, 13), (21, 35), (31, 35), (24, 55), (46, 29), (34, 29)], INK, MILK, 3)
                d.line((6, 36, 16, 36), BELT, 4)
                d.line((48, 36, 59, 36), BELT, 4)
            else:
                d.ellipse((12, 15, 51, 55), MILK, INK, 3)
                for a in (0, 180):
                    d.pieslice((14, 17, 49, 53), a, a+90, INK)
        elif cell in (PIN, EAR, SOCKET):
            d.rectangle((0, 0, 63, 63), {PIN: BELT, EAR: INK, SOCKET: STEEL}[cell])
            d.ellipse((8, 8, 55, 55), INK, STEEL, 4)
            d.ellipse((15, 15, 48, 48), BELT if cell != PIN else BODY, MILK, 4)
            d.ellipse((24, 24, 39, 39), INK)
        elif cell == CLIP:
            d.rectangle((0, 0, 63, 63), BELT)
            d.rectangle((22, 1, 41, 62), INK)
            d.rectangle((26, 11, 37, 52), STEEL, MILK, 2)
            d.rectangle((30, 19, 33, 44), BELT)
        elif cell == STRIPE:
            d.rectangle((0, 0, 63, 63), BELT)
        atlas.paste(tile, (64*(cell % 4), 64*(cell//4)))
    for suffix, channels in (('', (0, 1, 2)), ('_shirt', (3,)*3), ('_pants', (4,)*3)):
        rgb = Image.merge('RGB', [atlas.point([p[c] for p in PAINT] + [0]*(256-len(PAINT))) for c in channels])
        buf = BytesIO()
        if reaction:
            rgb.save(buf, 'PNG')
        else:
            rgb.save(buf, 'TGA', compression='tga_rle')
        yield style + reaction + suffix + ('.png' if reaction else '.tga'), buf.getvalue()


def cog():
    im = Image.new('RGBA', (64, 64))
    d = ImageDraw.Draw(im)
    outline = []
    for i in range(8):
        for angle, radius in ((-22.5, 23), (-12, 23), (-9, 31), (9, 31), (12, 23)):
            a = radians(45*i+angle)
            outline.append((32+cos(a)*radius, 32+sin(a)*radius))
    d.polygon(outline, (222, 239, 255), (37, 51, 77), width=2)
    d.ellipse((12, 12, 52, 52), (77, 96, 121))
    d.ellipse((17, 17, 47, 47), (255, 179, 51))
    d.ellipse((23, 23, 41, 41), (0, 0, 0, 0), (25, 38, 59), 2)
    buf = BytesIO()
    im.save(buf, 'PNG')
    return buf.getvalue()


# Legs precede Spine1: CSQC can blend a separate upper-body pose from here.
BONES = [('Hip', None, (0, 0, 32))]
SIDES = (('_L', 1), ('_R', -1))
for side, sign in SIDES:
    BONES.extend([('UpperLeg'+side, 'Hip', (0, sign*5, 31)),
                  ('LowerLeg'+side, 'UpperLeg'+side, (0, sign*5, 17.5)),
                  ('Foot'+side, 'LowerLeg'+side, (0, sign*5, 4))])
BONES.extend([('Spine1', 'Hip', (0, 0, 36)), ('Spine2', 'Spine1', (0, 0, 46)),
              ('Neck', 'Spine2', (0, 0, 55)), ('Head', 'Neck', (0, 0, 62))])
for side, sign in SIDES:
    BONES.extend([('UpperArm'+side, 'Spine2', (0, sign*11.4, 49)),
                  ('LowerArm'+side, 'UpperArm'+side, (0, sign*11.4, 38)),
                  ('Hand'+side, 'LowerArm'+side, (0, sign*11.4, 27))])
INDEX = {name: i for i, (name, _, _) in enumerate(BONES)}


def poses():
    # Local bends about X (outward on the left), Y (backward), and Z (turn).
    def arms(l, r):
        return {'UpperArm_L': l[:2], 'LowerArm_L': (0, l[2]),
                'UpperArm_R': (-r[0], r[1]), 'LowerArm_R': (0, r[2])}
    yield 'idle', arms((3, 8, -19), (3, 5, -12))
    for step in range(6):
        swing = sin(radians(60*step + 30))
        pose = {'Spine1': (0, 9, -9*swing), 'Neck': (0, -9, 9*swing)}
        for side, sign in SIDES:
            reach = swing*sign
            pose['UpperLeg'+side] = (2*sign, -31*reach-11)
            pose['LowerLeg'+side] = (0, 17 + 44*max(0, cos(radians(60*step + 30))*sign))
            pose['UpperArm'+side] = (6*sign, 36*reach+7)
            pose['LowerArm'+side] = (0, -45+12*reach)
        yield 'stride%d' % step, pose
    surf = arms((62, -34, -22), (42, 48, -16))
    surf.update(Spine1=(9, 13, -28), Neck=(-7, -11, 28), UpperLeg_L=(10, -44),
                LowerLeg_L=(0, 42), UpperLeg_R=(-9, 16), LowerLeg_R=(0, 31))
    yield 'carve', surf
    yield 'cheer', arms((31, -29, -22), (84, -52, -67))

    yield 'crouch', stance(True)
    yield from gait('low', duck=True)
    yield from gait('side', lateral=True)
    yield from gait('low_side', duck=True, lateral=True)
    yield from gait('walk')
    yield 'brace', arms((10, -4, -107), (10, -4, -107))


def gait(name, duck=False, lateral=False):
    for step in range(6):
        yield name+str(step), stance(duck, radians(60*step), lateral)


def stance(duck, phase=None, lateral=False):
    # Two equal links: place the ankle, bisect the knee bend, undo both
    # rotations at the boot. The supporting sole stays at z=0 through a step.
    swing = sin(phase) if phase is not None else 0
    lift = cos(phase) if phase is not None else 0
    lean = 22 if duck else 8
    twist = (4 if duck else 9)*swing
    drop = (15.6 if duck else 1) + (0.6 if duck else 2)*swing*swing
    seat = -5 if duck else 0
    pose = {'offset': (seat, 0, -drop), 'Spine1': (0, lean, -twist), 'Neck': (0, -lean, twist)}
    for side, sign in SIDES:
        reach = swing*sign
        x = -seat + (0 if lateral else (5 if duck else 11)*reach)
        y = sign*((1 if duck else 0) + ((4 + 4*swing) if lateral else 0))
        z = 27-drop-(2 if duck else 4)*max(0, lift*sign)
        roll = degrees(atan2(y, z))
        half = degrees(acos(hypot(x, y, z)/27))
        pitch = -degrees(atan2(x, hypot(y, z)))-half
        pose['UpperLeg'+side] = (roll, pitch)
        pose['LowerLeg'+side] = (0, 2*half)
        pose['Foot'+side] = (-roll, -pitch-2*half)
        pose['UpperArm'+side] = (sign*(12 if duck else 6), (18 if duck else 33)*reach-lean+8)
        pose['LowerArm'+side] = (0, (-68 if duck else -43)+10*reach)
    return pose


def local_transform(name, parent, pos, pose):
    origin = BONES[INDEX[parent]][2] if parent else (0, 0, 24)
    delta = tuple(x-y for x, y in zip(pos, origin))
    if not parent and 'offset' in pose:
        delta = tuple(x+y for x, y in zip(delta, pose['offset']))
    a, b, *turn = pose.get(name, (0, 0))
    x, y, z = map(radians, (a/2, b/2, sum(turn)/2))
    sx, sy, sz, cx, cy, cz = sin(x), sin(y), sin(z), cos(x), cos(y), cos(z)
    # Swing the entire leg sideways (Rx Ry); the boot undoes it in Ry Rx order.
    xy = sx*sy if 'offset' in pose and name.startswith('UpperLeg') else -sx*sy
    return (*delta, sx*cy*cz-cx*sy*sz, cx*sy*cz+sx*cy*sz, cx*cy*sz+xy*cz, cx*cy*cz-xy*sz, 1, 1, 1)


class Mesh:
    def __init__(self):
        self.verts = {}
        self.tris = []

    def face(self, bone, colour, points):
        # Clockwise in IQM, UV origin at the top. Plain swatches leave a wide
        # gutter even at distance; never degenerate the tangent basis to one UV.
        p, q, r = points[:3]
        a, b, c = (q[i]-p[i] for i in range(3))
        d, e, f = (r[i]-p[i] for i in range(3))
        n = (b*f-c*e, c*d-a*f, a*e-b*d)
        length = sqrt(sum(v*v for v in n))
        normal = tuple(v/length for v in n)
        idx = []
        for i, (x, y, z) in enumerate(points):
            if len(points) == 4:
                u, v = ((-1, 1), (1, 1), (1, -1), (-1, -1))[i]
            else:
                t = radians(360*i/len(points))
                u, v = cos(t), sin(t)
            radius = 27 if colour >= BIB else 4
            uv = ((64*(colour % 4)+32+radius*u)/256, (64*(colour//4)+32+radius*v)/256)
            joint = bone[z] if isinstance(bone, dict) else bone
            key = ((x, y, z-24), uv, normal, INDEX[joint])
            idx.append(self.verts.setdefault(key, len(self.verts)))
        for i in range(2, len(idx)):
            self.tris.append((idx[0], idx[i], idx[i-1]))

    def shell(self, bone, y, rings, x=0, panel=None, round=False, hub=None):
        # Ring: absolute height, forward and lateral radii, paint up to next ring.
        outline = [(1, -.68), (1, .68), (.6, 1), (-.6, 1), (-1, .68),
                   (-1, -.68), (-.6, -1), (.6, -1)]
        if round:
            sides = 8 if hub else 6
            outline = [(cos(radians((i-.5)*360/sides)), sin(radians((i-.5)*360/sides))) for i in range(sides)]
        for k, (z, rx, ry, paint) in enumerate(rings):
            ring = [(x+rx*u, y+ry*v, z) for u, v in outline]
            if not k:
                self.face(bone, paint, ring[::-1])
            else:
                for i in range(len(ring)):
                    j = (i+1) % len(ring)
                    mat = rings[k-1][3]
                    if panel and panel[0] == k-1:
                        if i == 0:
                            mat = panel[1]
                        if i == 4:
                            mat = panel[2]
                    if hub and k == 2 and i in (2, 6):
                        mat = hub
                    self.face(bone, mat, (prev[i], prev[j], ring[j], ring[i]))
            prev = ring
        self.face(bone, paint, ring)

    def ball(self, bone, y, z, radius, colour=BELT):
        hub = (PIN if colour == BELT else SOCKET) if y else None
        self.shell(bone, y, [(z+h*radius, r*radius, r*radius, colour)
                             for h, r in ((-.94, .37), (-.4, .99), (.4, .99), (.94, .37))], round=True, hub=hub)


def mannequin(ghost=False):
    m = Mesh()
    m.shell('Hip', 0, [(28.5, 3, 5, INK), (31.5, 5, 8, SHADE), (33, 5.1, 8.1, BELT),
                       (35.4, 5.1, 8.1, INK), (36, 4, 6, INK)], panel=(2, CLIP, BELT))
    m.ball('Spine1', 0, 37, 4.5, STEEL)
    m.shell('Spine1', 0, [(38, 3.5, 5, INK), (40, 4.7, 6, BODY), (50.8, 6, 9.2, BODY),
                          (53.5, 4, 6.2, INK)], panel=(1, BIB, BACK))
    m.ball('Neck', 0, 55, 3.6)
    m.shell('Head', 0, [(56.5, 4, 4, SHADE), (58.75, 6.4, 6.8, INK), (65.25, 6.4, 6.8, BELT),
                        (66.2, 6.5, 6.9, BODY), (68.7, 4.1, 4.8, BODY)], panel=(1, FACE, SHADE), hub=EAR)
    for side, sign in SIDES:
        y = sign*11.4
        upper, lower = 'UpperArm'+side, 'LowerArm'+side
        m.ball(upper, y, 49, 4.65)
        m.shell(upper, y, [(39, 2.3, 2.3, INK), (42, 2.75, 2.75, BODY), (46, 2.75, 2.75, BODY)], round=True)
        m.ball(lower, y, 38, 3.65, STEEL)
        m.shell(lower, y, [(27, 2.4, 2.4, STRIPE), (30, 3.6, 3.5, BODY),
                            (34.8, 4, 3.7, INK), (36.3, 2.4, 2.4, INK)], round=True)
        m.shell('Hand'+side, y, [(22, 2, 1.7, INK), (23.5, 3.6, 3, MILK), (27, 3.2, 2.9, INK),
                                 (28, 2.1, 2, INK)], x=.7, round=True)
        if ghost:
            continue
        y = sign*5
        upper, lower = 'UpperLeg'+side, 'LowerLeg'+side
        m.ball(upper, y, 30, 4.2, STEEL)
        m.shell(upper, y, [(19, 2.9, 2.9, INK), (21, 3.8, 3.8, SHADE),
                            (27.5, 4.4, 4.4, INK), (29, 3, 3, INK)], round=True)
        m.ball(lower, y, 17.5, 4.25)
        m.shell(lower, y, [(4, 2.7, 2.7, INK), (7, 3.1, 3.1, BODY),
                            (12, 3.65, 3.65, STRIPE), (14.5, 2.6, 2.6, STEEL)], round=True)
        m.shell('Foot'+side, y, [(0, 6.4, 3.7, INK), (1.5, 6.6, 3.9, MILK),
                                 (2.6, 6.6, 3.9, SHADE), (5.2, 4.1, 3.2, BODY)], x=1.6)
    if ghost:
        # Same rig and single draw. Weight entire rings, including both copies
        # of each seam, to the six unused leg joints. See RM_GhostTail.
        rings = [(32, 4.4, 7, BELT), (28, 5.1, 7.5, LIGHT), (23, 5, 6.5, MILK),
                 (18, 4, 5, LIGHT), (13, 2.9, 3.5, LIGHT), (8, 1.7, 2, MILK),
                 (4, .24, .32, LIGHT)]
        weights = {ring[0]: joint[0] for ring, joint in zip(rings, BONES)}
        m.shell(weights, 0, rings[::-1])
    return m


def first_person(mesh):
    # Same skeleton, bind pose, palette and joint indices as the full body.
    legs = Mesh()
    indices = {}
    for vertex, index in mesh.verts.items():
        if BONES[vertex[3]][0].startswith(('UpperLeg', 'LowerLeg', 'Foot')):
            indices[index] = legs.verts[vertex] = len(legs.verts)
    legs.tris = [tuple(indices[i] for i in tri) for tri in mesh.tris if tri[0] in indices]
    return legs


def iqm(mesh, fade=False):
    data = bytearray(124)
    text = bytearray(b'\0')

    def string(s):
        pos = len(text)
        text.extend(s.encode('ascii') + b'\0')
        return pos

    def lump(raw):
        data.extend(b'\0'*(-len(data) % 4))
        pos = len(data)
        data.extend(raw)
        return pos

    def records(fmt, rows):
        return lump(b''.join(pack('<'+fmt, *row) for row in rows))

    mats = [string('models/ragman/'+s+face) for face in FACES for s in SKINS]
    count = len(mats)
    skins = pack('<3I', count, count, count) + b''.join(pack('<2I', mat, 0) for mat in mats)
    skins += b''.join(pack('<2If', i, 1, 1) for i in range(count))
    ext = lump(pack('<4I', string('FTE_SKINS'), len(skins), lump(skins), 0))
    n = len(mesh.verts)
    model = lump(pack('<6I', string('Ragdoll Man'), mats[0], 0, n, 0, len(mesh.tris)))
    positions, coords, normals, bones = zip(*mesh.verts)
    fields = [(0, 0, 7, 3, records('3f', positions)),
                             (1, 0, 7, 2, records('2f', coords)),
                             (2, 0, 7, 3, records('3f', normals)),
                             (4, 0, 1, 4, records('4B', ((b, 0, 0, 0) for b in bones))),
                             (5, 0, 1, 4, lump(bytes([255, 0, 0, 0])*n))]
    if fade:
        # Bind-space alpha rides with the thigh as it bends, not world Z.
        # P2915: most of the thigh (17.5 the knee, 30 the hip), not just the knee.
        alpha = (min(1.0, max(0.0, (33.9 - (z + 24))/6.4)) for x, y, z in positions)
        fields.append((6, 0, 7, 4, records('4f', ((1, 1, 1, a) for a in alpha))))
    arrays = records('5I', fields)
    tris = records('3I', mesh.tris)
    joints = records('Ii10f', ((string(name), INDEX.get(parent, -1), *local_transform(name, parent, p, {}))
                               for name, parent, p in BONES))
    keys = list(poses())
    anims = records('IIIfI', ((string(name), i, 1, 10, 0) for i, (name, _) in enumerate(keys)))
    # IQM poses store per-channel minima and 16-bit steps. Constant channels
    # (including every non-root translation and scale) cost nothing in the frame stream.
    pose_data = []
    frames = [[] for _ in keys]
    for name, parent, p in BONES:
        samples = [local_transform(name, parent, p, pose) for _, pose in keys]
        mask, offsets, steps = 0, [], []
        for i, values in enumerate(zip(*samples)):
            lo, hi = min(values), max(values)
            offsets.append(lo)
            steps.append((hi-lo)/65535)
            if hi != lo:
                mask |= 1 << i
                for row, value in zip(frames, values):
                    row.append(round((value-lo)/steps[-1]))
        pose_data.append((INDEX.get(parent, -1), mask, *offsets, *steps))
    pose_offset = records('iI20f', pose_data)
    channels = len(frames[0])
    frame_offset = records(f'{channels}H', frames)
    # Conservative for interpolated poses, including the raised glove.
    bounds = records('8f', [(-40, -40, -28, 40, 40, 56, 57, 80)]*len(keys))
    text_offset = lump(text)
    data.extend(b'\0'*(-len(data) % 4))
    pack_into('<16s27I', data, 0, b'INTERQUAKEMODEL\0', 2, len(data), 0, len(text), text_offset,
              1, model, len(fields), n, arrays, len(mesh.tris), tris, 0, len(BONES), joints, len(BONES),
              pose_offset, len(keys), anims, len(keys), channels, frame_offset, bounds, 0, 0, 1, ext)
    return bytes(data)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--apply', action='store_true', help='write files instead of checking them')
    args = parser.parse_args()
    mesh = mannequin()
    files = {'ragman.iqm': iqm(mesh), 'ghost.iqm': iqm(mannequin(ghost=True)), 'cog.png': cog(),
             'legs.iqm': iqm(first_person(mesh), fade=True)}
    for face in FACES:
        for style in SKINS:
            files.update(paint(style, face))
    if args.apply:
        OUT.mkdir(parents=True, exist_ok=True)
    for name, payload in files.items():
        path = OUT / name
        if args.apply:
            path.write_bytes(payload)
        elif path.read_bytes() != payload:
            raise SystemExit(f'{path} is stale; run {Path(__file__).name} --apply')
    print(f'{len(mesh.verts)} vertices, {len(mesh.tris)} triangles, {len(BONES)} bones, '
          f'{len(files)} files, {sum(map(len, files.values()))} bytes')


if __name__ == '__main__':
    main()
