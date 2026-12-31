#!/usr/bin/env python3
"""Check Quake player collision capsules and anatomical joint limits.

Optionally pass --pak to verify against a locally installed Quake remaster PAK.
The test reads the mesh and weapon vertex weights; no assets are written.
"""
import argparse
from math import cos, pi, radians, sin, sqrt
from pathlib import Path
import re
import struct

ROOT = Path(__file__).resolve().parents[1]
RIG = ROOT / 'ftesurf/scripts/wos_quake/player.doll'
LIMBS = {'leftthigh': 'LowerLeg_L', 'rightthigh': 'LowerLeg_R', 'leftshin': 'Foot_L',
         'rightshin': 'Foot_R', 'leftupper': 'LowerArm_L', 'rightupper': 'LowerArm_R',
         'leftforearm': 'Hand_L', 'rightforearm': 'Hand_R'}
HINGES = {'left_knee', 'right_knee', 'left_elbow', 'right_elbow'}
BALLS = {'waist', 'neck', 'left_hip', 'right_hip', 'left_shoulder', 'right_shoulder'}


def read_rig(path):
    bodies, joints, body_default, joint_default = {}, {}, {}, {}
    current = None
    for line in path.read_text().splitlines():
        fields = line.split('//', 1)[0].split()
        if not fields:
            continue
        key, *args = fields
        if key == 'updatebody':
            current = body_default
        elif key == 'updatejoint':
            current = joint_default
        elif key == 'body':
            name, bone = args
            current = bodies[name] = dict(body_default, bone=bone)
        elif key == 'joint':
            name, parent, child = args
            current = joints[name] = dict(joint_default, parent=parent, child=child)
        else:
            current[key] = args
    return bodies, joints


def dot(v, w):
    return sum(a * b for a, b in zip(v, w))


def cross(v, w):
    return (v[1] * w[2] - v[2] * w[1], v[2] * w[0] - v[0] * w[2], v[0] * w[1] - v[1] * w[0])


def rotate(q, p):
    # MD5 stores XYZ of a unit quaternion, with the negative root for W.
    qw = -sqrt(max(0, 1 - dot(q, q)))
    t = tuple(2 * x for x in cross(q, p))
    return tuple(a + qw * b + c for a, b, c in zip(p, t, cross(q, t)))


def read_mesh(path):
    with path.open('rb') as f:
        magic, off, size = struct.unpack('<4sII', f.read(12))
        assert magic == b'PACK'
        f.seek(off)
        for name, start, length in struct.iter_unpack('<56sII', f.read(size)):
            if name.split(b'\0', 1)[0] == b'progs/player.md5mesh':
                f.seek(start)
                text = f.read(length).decode('ascii')
                break
        else:
            raise AssertionError('PAK has no remaster player mesh')
    return text


def read_bones(text):
    rows = re.findall(r'^\s*"([^"\n]+)"\s+-?\d+\s+\(([^)]+)\)\s+\(([^)]+)\)', text, re.MULTILINE)
    return {name: (tuple(map(float, pos.split())), tuple(map(float, quat.split())))
            for name, pos, quat in rows}


def weapon_verts(text, bone):
    # Same membership rule as keepbone: every nonzero weight is on this bone.
    for mesh in re.findall(r'\bmesh\s*\{(.*?)\}', text, re.DOTALL):
        weights = {int(i): (int(j), float(w), tuple(map(float, p.split())))
                   for i, j, w, p in re.findall(r'\bweight\s+(\d+)\s+(\d+)\s+(\S+)\s+\(([^)]*)\)', mesh)}
        for start, count in re.findall(r'\bvert\s+\d+\s+\([^)]*\)\s+(\d+)\s+(\d+)', mesh):
            ww = [weights[i] for i in range(int(start), int(start) + int(count)) if weights[i][1] > 0]
            if ww and all(j == bone for j, _, _ in ww):
                yield tuple(sum(w * p[k] for _, w, p in ww) for k in range(3))


def check_weapons(text, bone_names):
    for name in ('Gun', 'Axe'):
        props, joints = read_rig(RIG.with_name(f'{name.lower()}.doll'))
        body = props['weapon']
        assert len(props) == 1 and not joints and body['bone'] == name
        assert body['shape'] == ['box'] and body['spawnpose'] == ['current']
        dims, offset = map(float, body['dimensions']), map(float, body['offset'])
        dims, offset = tuple(dims), tuple(offset)
        assert len(dims) == 3 and len(offset) == 3 and dims[1] == max(dims)
        points = list(weapon_verts(text, bone_names.index(name)))
        assert points, name
        for extent, middle, coordinates in zip(dims, offset, zip(*points)):
            margin = (min(coordinates) - (middle - extent / 2), middle + extent / 2 - max(coordinates))
            assert all(0 <= pad <= 0.6 for pad in margin), (name, margin)


def check(pak=None):
    bodies, joints = read_rig(RIG)
    assert len(bodies) == 11 and set(joints) == HINGES | BALLS
    used = set()
    for name, joint in joints.items():
        child = joint['child']
        assert child not in used and child in bodies and joint['parent'] in bodies
        used.add(child)
        axis = tuple(map(float, joint['axis']))
        assert abs(dot(axis, axis) - 1) < 0.025, name
        high = float(joint['histop'][0])
        if name in HINGES:
            assert joint['type'] == ['hinge']
            assert -0.1 < float(joint['lostop'][0]) <= 0 < high < pi, name
        else:
            assert joint['type'] == ['point'] and 0 < high <= pi / 2, name
            assert float(joint['lostop2'][0]) < 0 < float(joint['histop2'][0]), name
    assert used == bodies.keys() - {'pelvis'}
    for name in LIMBS:
        body = bodies[name]
        assert body['shape'] == ['capsule'] and body['animate'] == ['0'], name
        width, depth, shaft = map(float, body['dimensions'])
        assert width == depth and width > 0 and shaft > 0, name
        x, y, z, pitch, yaw, roll = map(float, body['offset'])
        assert y > 0 and pitch == yaw == 0 and roll == 90, name
    if pak:
        text = read_mesh(pak)
        bones = read_bones(text)
        check_weapons(text, list(bones))
        assert all(body['bone'] in bones for body in bodies.values())
        assert all(set(j.get('pivot', [])) <= bones.keys() for j in joints.values())
        for name, tip in LIMBS.items():
            body = bodies[name]
            start, q = bones[body['bone']]
            end, _ = bones[tip]
            span = tuple(b - a for a, b in zip(start, end))
            roll = radians(float(body['offset'][5]))
            axis = rotate(q, (0, sin(roll), cos(roll)))
            offset = rotate(q, tuple(map(float, body['offset'][:3])))
            assert dot(span, axis) / sqrt(dot(span, span)) > 0.99, name
            assert sqrt(sum((a - b / 2) ** 2 for a, b in zip(offset, span))) < 0.2, name


if __name__ == '__main__':
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('--pak', type=Path, help='installed Quake/rerelease/id1/pak0.pak')
    args = cli.parse_args()
    check(args.pak)
    print('Quake rig: 11 bodies, 8 limb capsules, 4 one-way hinges, 6 limited ball joints')
    if args.pak:
        print('Quake props: both Y-aligned collision boxes bound the mounted weapon geometry')
