#!/usr/bin/env python3
"""Read the shipped IQM, not just the exporter. No Steam files or engine required."""
from pathlib import Path
from struct import unpack_from
import unittest

from PIL import Image, ImageChops

import shipguard
import updatefeed

ROOT = Path(__file__).resolve().parents[1]
ART = ROOT / 'ftesurf/models/ragman'
RIG = ROOT / 'ftesurf/scripts/ragman.doll'
MODEL = ART / 'ragman.iqm'
SKINS = ('breaker', 'pulse', 'impact')


class RagdollManTest(unittest.TestCase):
    def setUp(self):
        self.data = MODEL.read_bytes()
        magic, *self.h = unpack_from('<16s27I', self.data)
        self.assertEqual(magic, b'INTERQUAKEMODEL\0')
        self.assertEqual(self.h[:2], [2, len(self.data)])
        self.text = self.data[self.h[4]:self.h[4]+self.h[3]]

    def rows(self, fmt, count, start):
        from struct import Struct
        record = Struct('<'+fmt)
        return list(record.iter_unpack(self.data[start:start+count*record.size]))

    def name(self, pos):
        return self.text[pos:self.text.index(0, pos)].decode('ascii')

    def test_first_person_legs(self):
        data = (ART / 'legs.iqm').read_bytes()
        magic, *h = unpack_from('<16s27I', data)
        self.assertEqual((magic, h[0], h[1], h[13]), (b'INTERQUAKEMODEL\0', 2, len(data), self.h[13]))
        self.assertEqual(data[h[14]:h[14]+48*h[13]], self.data[self.h[14]:self.h[14]+48*h[13]])
        arrays = {kind: offset for kind, _, _, _, offset in
                  (unpack_from('<5I', data, h[9]+20*i) for i in range(h[7]))}
        opacity = [unpack_from('<4f', data, arrays[6]+16*i)[3] for i in range(h[8])]
        self.assertEqual((min(opacity), max(opacity)), (0, 1))
        joints = {self.name(unpack_from('<I', data, h[14]+48*data[arrays[4]+4*i])[0]) for i in range(h[8])}
        self.assertEqual(joints, {part+'_'+side for part in ('UpperLeg', 'LowerLeg', 'Foot') for side in 'LR'})
        # The first-person subset uses the body's exact winding and normals.
        # Check the actual exported indices, not the generator's in-memory mesh.
        def faces(blob, header):
            fields = {kind: start for kind, _, _, _, start in
                      (unpack_from('<5I', blob, header[9]+20*i) for i in range(header[7]))}
            vertices = [(unpack_from('<3f', blob, fields[0]+12*i),
                         unpack_from('<3f', blob, fields[2]+12*i)) for i in range(header[8])]
            for t in range(header[10]):
                yield tuple(vertices[k] for k in unpack_from('<3I', blob, header[11]+12*t))
        body = set(faces(self.data, self.h))
        self.assertGreater(h[10], 0)
        for face in faces(data, h):
            self.assertIn(face, body)

    def test_geometry(self):
        h = self.h
        self.assertEqual(h[5], 1)  # one surface, even with all the visible joints
        self.assertLess(h[10], 1500)
        arrays = {kind: offset for kind, _, _, _, offset in self.rows('5I', h[7], h[9])}
        pts = self.rows('3f', h[8], arrays[0])
        norms = self.rows('3f', h[8], arrays[2])
        bones = self.rows('4B', h[8], arrays[4])
        self.assertEqual(set(self.rows('4B', h[8], arrays[5])), {(255, 0, 0, 0)})
        self.assertLess(max(b[0] for b in bones), h[13])
        for i, j, k in self.rows('3I', h[10], h[11]):
            self.assertEqual(bones[i], bones[j])
            self.assertEqual(bones[j], bones[k])
            a, b, c = (u-v for u, v in zip(pts[j], pts[i]))
            d, e, f = (u-v for u, v in zip(pts[k], pts[i]))
            cross = (b*f-c*e, c*d-a*f, a*e-b*d)
            self.assertLess(sum(u*v for u, v in zip(cross, norms[i])), 0, 'clockwise winding')
        self.assertEqual(min(z for x, y, z in pts), -24)
        self.assertLessEqual(max(abs(y) for x, y, z in pts), 16)
        self.assertLess(max(z for x, y, z in pts) + 24, 69)

    def test_stick_audio(self):
        import tempfile
        import wave
        import stick_sounds
        import struct
        listing = (ROOT / 'src/release/release.ps1').read_text(encoding='utf-8-sig')
        explicit = shipguard.ps_strings(shipguard.ps_array(listing, 'ShipGameFiles'))
        with tempfile.TemporaryDirectory() as tmp:
            for cue, level, duration in [(stick_sounds.swing, .87, .38), (stick_sounds.homerun, .92, 1.08),
                                         (stick_sounds.crack_wood, .93, .46), (stick_sounds.crack_bat, .93, 1.05),
                                         (stick_sounds.crack_stick, .95, .42)]:
                name = cue.__name__ + '.wav'
                path = ROOT / 'ftesurf/sound/ragman' / name
                rel = path.relative_to(ROOT).as_posix()
                self.assertIn(rel, explicit)
                self.assertTrue(updatefeed.managed(rel))
                output = Path(tmp) / name
                stick_sounds.render(output, cue, level)
                with wave.open(str(path)) as wav, wave.open(str(output)) as generated:
                    self.assertEqual((wav.getnchannels(), wav.getsampwidth(), wav.getframerate()), (1, 2, 22050))
                    count = round(duration * 22050)
                    self.assertEqual(wav.getnframes(), count)
                    samples = struct.unpack(f'<{count}h', wav.readframes(count))
                    expected = struct.unpack(f'<{count}h', generated.readframes(count))
                    self.assertLessEqual(max(abs(a-b) for a, b in zip(samples, expected)), 1)
                    self.assertEqual((samples[0], samples[-1]), (0, 0))
                    self.assertTrue(24000 < max(map(abs, samples)) < 31500)
                    peak = max(range(count), key=lambda i: abs(samples[i])) / 22050
                    if cue == stick_sounds.swing:
                        self.assertTrue(.09 < peak < .25)
                    elif cue == stick_sounds.homerun:
                        self.assertLess(peak, .05)
                        self.assertGreater(max(map(abs, samples[11025:])), 650)  # ringing tail
                    else:
                        self.assertLess(peak, .005)     # P2488: the crack leads
                        late = max(map(abs, samples[round(.3 * 22050):]))
                        if cue == stick_sounds.crack_bat:
                            self.assertGreater(late, 1500)  # the metal ting rings on
                        else:
                            self.assertLess(late, 400)      # wood and the firecracker are dead by 0.3 s

    def test_robot_oil(self):
        from ragman_fx import oil
        listing = (ROOT/'src/release/release.ps1').read_text()
        for i in range(5):
            self.assertIn(f"'ftesurf/models/ragman/oil{i}.png'", listing)
        for i, thickness in [(3, 0), (0, 0.5), (4, 1)]:
            with Image.open(ART/f'oil{i}.png') as image:
                self.assertEqual(image.size, (256, 256))
                self.assertEqual(image.tobytes(), oil(thickness).tobytes())
                self.assertEqual(image.getpixel((0, 0))[3], 0)
                self.assertGreater(image.getpixel((128, 128))[3], 190)
                # Oil is dark with warm highlights, never a coolant hue.
                r, g, b, alpha = image.split()
                self.assertGreater(r.getextrema()[1], 100)
                self.assertLess(ImageChops.subtract(g, r).getextrema()[1], 10)
                self.assertLess(ImageChops.subtract(b, r).getextrema()[1], 20)
                self.assertEqual(alpha.getextrema()[1], round(255*(.78 + thickness*.2)))

    def test_ghost_mesh(self):
        joints = self.rows('Ii10f', self.h[13], self.h[14])
        normal_tris = self.h[10]
        self.data = (ART/'ghost.iqm').read_bytes()
        magic, *h = unpack_from('<16s27I', self.data)
        self.assertEqual(magic, b'INTERQUAKEMODEL\0')
        self.assertEqual(h[:2], [2, len(self.data)])
        self.assertEqual(h[5], 1)
        self.assertLess(h[10], normal_tris)
        self.assertEqual(joints, self.rows('Ii10f', h[13], h[14]))
        self.assertEqual(self.text, self.data[h[4]:h[4]+h[3]])
        arrays = {kind: offset for kind, _, _, _, offset in self.rows('5I', h[7], h[9])}
        points = self.rows('3f', h[8], arrays[0])
        weights = self.rows('4B', h[8], arrays[4])
        # All copies of each ring travel together; no remaining boot or
        # thigh vertices, no gaps between segments when the tail bends.
        rings = [set() for _ in range(6)]
        for (x, y, z), (bone, *_) in zip(points, weights):
            if 1 <= bone <= 6:
                rings[bone-1].add((x, y, z+24))
        self.assertEqual([len(r) for r in rings], [8]*6)
        self.assertEqual([{p[2] for p in r} for r in rings], [{28}, {23}, {18}, {13}, {8}, {4}])
        self.assertIn("'ftesurf/models/ragman/ghost.iqm'", (ROOT/'src/release/release.ps1').read_text())

    def test_rig_and_animation(self):
        h = self.h
        bones = self.rows('Ii10f', h[13], h[14])
        points, names = [], []
        for name, parent, x, y, z, *rest in bones:
            self.assertEqual(rest, [0, 0, 0, 1, 1, 1, 1])
            self.assertLess(parent, len(points))
            p = points[parent] if parent != -1 else (0, 0, 24)
            points.append(tuple(a+b for a, b in zip(p, (x, y, z))))
            names.append(self.name(name))
        self.assertEqual(points[names.index('Head')], (0, 0, 62))
        self.assertLess(names.index('Foot_R'), names.index('Spine1'))
        self.assertLess(names.index('Spine1'), names.index('Spine2'))
        anims = self.rows('IIIfI', h[17], h[18])
        expected = ['idle', *(f'stride{i}' for i in range(6)), 'carve', 'cheer', 'crouch',
                    *(f'{gait}{i}' for gait in ('low', 'side', 'low_side', 'walk') for i in range(6)), 'brace']
        self.assertEqual([self.name(a[0]) for a in anims], expected)
        self.assertEqual([(a[1], a[2]) for a in anims], [(i, 1) for i in range(len(expected))])
        self.assertEqual(h[19], len(expected))
        self.assertEqual(h[13], h[15])
        poses = self.rows('iI20f', h[15], h[16])
        self.assertEqual([p[0] for p in poses], [b[1] for b in bones])
        self.assertEqual(sum(p[1].bit_count() for p in poses), h[20])
        frames = self.rows(f'{h[20]}H', h[19], h[21])
        self.assertEqual(len(set(frames)), len(expected))
        for row in frames:
            channels = iter(row)
            for parent, mask, *values in poses:
                self.assertFalse(mask & ~(0x7d if parent == -1 else 0x78), 'only Hip can translate')
                sample = [values[i] + (values[10+i]*next(channels) if mask & 1 << i else 0) for i in range(10)]
                self.assertAlmostEqual(sum(v*v for v in sample[3:7]), 1, places=4)
        bodies, joined, joints = {}, set(), {}
        for line in RIG.read_text().splitlines():
            parts = line.split()
            if parts[:1] == ['body']:
                _, label, bone = parts
                self.assertIn(bone, names)
                self.assertNotIn(bone, bodies.values())
                bodies[label] = bone
            if parts[:1] == ['joint']:
                _, joint, parent, child = parts
                joints[joint] = child
                self.assertIn(parent, bodies)
                self.assertIn(child, bodies)
                self.assertNotIn(child, joined)
                # The child's pivot must belong to the nearest simulated ancestor.
                i = bones[names.index(bodies[child])][1]
                while i >= 0 and names[i] not in bodies.values():
                    i = bones[i][1]
                self.assertGreaterEqual(i, 0)
                self.assertEqual(names[i], bodies[parent])
                joined.add(child)
        self.assertEqual(len(bodies), 11)
        self.assertEqual(joined, set(bodies)-{'seat'})
        self.assertEqual(bodies['chest'], 'Spine1')  # QP_SeedDoll pushes this body
        for side in 'lr':  # RM_Impact releases only the two terminal joints
            self.assertEqual(joints['elbow_'+side], side+'forearm')
            self.assertEqual(joints['knee_'+side], side+'shin')
            # RM_QueueLinks reconstructs each socket along the upper bone's -Z.
            for part, span in [('Arm', 11), ('Leg', 13.5)]:
                i = names.index('Lower'+part+'_'+side.upper())
                self.assertEqual(names[bones[i][1]], 'Upper'+part+'_'+side.upper())
                self.assertEqual(bones[i][2:5], (0, 0, -span))
        # Box3D's distal self-contact filter matches lowercase label substrings.
        self.assertEqual({b for b, bone in bodies.items() if bone.startswith('Lower')},
                         {'lforearm', 'rforearm', 'lshin', 'rshin'})

    def test_planted_feet_and_reach(self):
        # Decode the shipped bone chain without importing the procedural authoring code.
        def rotate(q, p):
            x, y, z, w = q
            a, b, c = p
            u, v, t = 2*(y*c-z*b), 2*(z*a-x*c), 2*(x*b-y*a)
            return a+w*u+y*t-z*v, b+w*v+z*u-x*t, c+w*t+x*v-y*u

        h = self.h
        bones = self.rows('Ii10f', h[13], h[14])
        poses = self.rows('iI20f', h[15], h[16])
        samples = {}
        for anim, row in zip(self.rows('IIIfI', h[17], h[18]), self.rows(f'{h[20]}H', h[19], h[21])):
            channels = iter(row)
            local = [[values[i] + (values[10+i]*next(channels) if mask & 1 << i else 0) for i in range(10)]
                     for _, mask, *values in poses]
            points = samples[self.name(anim[0])] = {}
            for i, (name, *_) in enumerate(bones):
                bone = self.name(name)
                p = (0, 0, -4) if bone.startswith('Foot') else (0, 0, 0)
                while i >= 0:
                    p = tuple(x+y for x, y in zip(local[i], rotate(local[i][3:7], p)))
                    i = bones[i][1]
                points[bone] = (p[0], p[1], p[2]+24)
        self.assertAlmostEqual(samples['idle']['Head'][2], 62, places=2)
        self.assertAlmostEqual(samples['crouch']['Head'][2], 45, delta=0.1)
        self.assertGreater(samples['crouch']['LowerLeg_L'][0], 8)
        for side in ('L', 'R'):
            self.assertGreater(samples['brace']['Hand_'+side][0], samples['idle']['Hand_'+side][0]+8)
        for key, pose in samples.items():
            if key == 'carve' or key.startswith('stride'):
                continue
            feet = [pose['Foot_'+side][2] for side in ('L', 'R')]
            self.assertAlmostEqual(min(feet), 0, delta=0.002, msg=key)
            if key[-1].isdigit():
                self.assertGreater(max(feet), 0.9, key)
        for gait, axis in (('walk', 0), ('low', 0), ('side', 1), ('low_side', 1)):
            travel = [samples[gait+str(i)]['Foot_L'][axis] for i in range(6)]
            self.assertGreater(max(travel)-min(travel), 6, gait)

    def test_skins_and_ship_list(self):
        h = self.h
        name, length, start, tail = unpack_from('<4I', self.data, h[26])
        reactions = ('', '_zap', '_out', '_lid', '_blink')
        names = ['models/ragman/'+n+face for face in reactions for n in SKINS]
        count = len(names)
        self.assertEqual((self.name(name), length, tail), ('FTE_SKINS', 12+20*count, 0))
        self.assertEqual(unpack_from('<3I', self.data, start), (count, count, count))
        mats = self.rows('2I', count, start+12)
        self.assertEqual([self.name(i) for i, _ in mats], names)
        self.assertEqual(self.rows('2If', count, start+12+8*count), [(i, 1, 1.) for i in range(count)])
        files = [MODEL, RIG, ART/'cog.png']
        with Image.open(files[-1]) as cog:
            self.assertEqual(cog.getchannel('A').getextrema(), (0, 255))
        eyes, chests, uniforms = set(), set(), set()
        for style in SKINS:
            textures = [ART / (style+part+'.tga') for part in ('', '_shirt', '_pants')]
            files.extend(textures)
            base, body, belt = [Image.open(p).convert('RGB') for p in textures]
            self.assertEqual(base.size, (256, 256))
            self.assertIsNone(ImageChops.multiply(body, belt).getbbox())
            self.assertGreater(body.getpixel((224, 32))[0], 220)
            self.assertGreater(belt.getpixel((32, 96))[0], 220)
            for mask in body, belt:
                self.assertIsNone(mask.crop((128, 128, 192, 192)).getbbox(), 'eyes are never tinted')
            face = base.crop((128, 128, 192, 192))
            eyes.add(face.tobytes())
            chests.add(base.crop((0, 128, 64, 192)).tobytes())
            shared = []
            for tile in base, body, belt:
                uniform = tile.copy()
                uniform.paste(0, (0, 128, 64, 192))
                shared.append(uniform.tobytes())
            uniforms.add(tuple(shared))
            faces = {face.tobytes()}
            height = 24
            for suffix in reactions[1:]:
                variants = [ART / (style+suffix+part+'.png') for part in ('', '_shirt', '_pants')]
                files.extend(variants)
                visor, shirt, pants = [Image.open(p).convert('RGB') for p in variants]
                self.assertIsNone(ImageChops.difference(body, shirt).getbbox())
                self.assertIsNone(ImageChops.difference(belt, pants).getbbox())
                variant = visor.crop((128, 128, 192, 192))
                faces.add(variant.tobytes())
                if suffix == '_zap':
                    # A bright zig-zag through the space BETWEEN the eyes,
                    # with both live pupil centres dark, not recoloured.
                    light = variant.convert('L')
                    self.assertTrue(all(light.getpixel((x, 32)) < 80 for x in (19, 44)))
                    self.assertGreater(light.getpixel((30, 46)), 180)
                    self.assertGreater(light.getpixel((22, 17)), 180)
                if suffix in ('_lid', '_blink'):
                    bounds = variant.convert('L').point(lambda v: v > 180).getbbox()
                    self.assertLess(bounds[3] - bounds[1], height)
                    height = bounds[3] - bounds[1]
                visor.paste(base.crop((128, 128, 192, 192)), (128, 128))
                self.assertIsNone(ImageChops.difference(base, visor).getbbox())
            self.assertEqual(len(faces), len(reactions))
            self.assertEqual(height, 3)
        self.assertEqual(len(eyes), 1)
        self.assertEqual(len(chests), 3)
        self.assertEqual(len(uniforms), 1, 'only the chest emblem varies between players')
        release = (ROOT / 'src/release/release.ps1').read_text(encoding='utf-8-sig')
        explicit = shipguard.ps_strings(shipguard.ps_array(release, 'ShipGameFiles'))
        # Keep the original art under 220 KiB; allow 24 KiB more for lids
        # plus the old budget's headroom for all 18 PNGs.
        self.assertLess(sum(f.stat().st_size for f in files if '_lid' not in f.stem and '_blink' not in f.stem), 220*1024)
        self.assertLess(sum(f.stat().st_size for f in files), 244*1024)
        for path in files:
            rel = path.relative_to(ROOT).as_posix()
            self.assertIn(rel, explicit)
            self.assertTrue(updatefeed.managed(rel), rel)


if __name__ == '__main__':
    unittest.main()
