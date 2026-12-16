"""Generate the robot crash sprites, decals and mono positional sounds (Pillow)."""
from math import cos, exp, sin, sqrt, tanh, tau
from pathlib import Path
from random import Random
from struct import pack
import wave

from PIL import Image, ImageChops, ImageDraw, ImageFilter

GAME = Path(__file__).resolve().parents[1] / 'ftesurf'
ART = GAME / 'models/ragman'
AUDIO = GAME / 'sound/ragman'
RATE = 44100


def oil(thickness):
    """A rounded oil film, with a broken reflection and a raised wet edge.

    Bake the lighting here: ordinary alpha decals, no scene or normal pass.
    """
    rng = Random(582 + int(thickness * 2))
    mask = Image.new('L', (512, 512))
    draw = ImageDraw.Draw(mask)
    phase = [rng.random() * tau for _ in range(6)]
    def radius(a):
        return 106 + thickness * 30 + sum(
            amp * sin(a * freq + p) for (freq, amp), p in
            zip(((3, 17), (5, 13), (7, 9), (11, 6), (16, 4), (23, 2)), phase))
    def point(a, r):
        return (256 + r * cos(a), 256 + r * sin(a))
    draw.polygon([point(a, radius(a)) for a in (i * tau / 256 for i in range(256))], 255)
    # Viscous lobes pull back into the main pool. Thin oil throws more beads.
    for i in range(56 - int(30 * thickness)):
        a = rng.random() * tau
        r = rng.uniform(radius(a) + 12, 228)
        size = rng.uniform(3, 14 + 4 * thickness)
        if i % 5 == 0:
            draw.line([point(a, radius(a) - 6), point(a, r)], 255, int(size * 1.2))
        x, y = point(a, r)
        draw.ellipse((x-size, y-size, x+size, y+size), 255)
    mask = mask.filter(ImageFilter.GaussianBlur(4 + 3 * thickness)).point(lambda x: min(255, max(0, (x - 70) * 5)))
    mask = mask.resize((256, 256), Image.Resampling.LANCZOS)
    height = mask.filter(ImageFilter.GaussianBlur(1.5 + 2.4 * thickness))
    pixels = Image.new('RGBA', mask.size)
    for y in range(1, 255):
        for x in range(1, 255):
            a = mask.getpixel((x, y))
            if not a:
                continue
            dx = (height.getpixel((x+1, y)) - height.getpixel((x-1, y))) / 64
            dy = (height.getpixel((x, y+1)) - height.getpixel((x, y-1))) / 64
            # A narrow warm reflected strip over a cool, smoky second lobe.
            f = (0.35*dx + 0.48*dy + 0.805) / sqrt(1 + dx*dx + dy*dy)
            ripple = sin(0.075*x + 0.13*y + 1.6*sin(0.09*x))
            shine = max(0, f) ** 24 * (0.55 + 0.4*ripple)
            film = 0.5 + 0.5*sin(0.084*y + 0.7*ripple + 0.02*x)
            pixels.putpixel((x, y), (round(8 + 19*film + 179*shine),
                                     round(7 + 12*film + 167*shine),
                                     round(10 + 10*(1-film) + 146*shine),
                                     round(a * (0.78 + 0.2*thickness))))
    return pixels


def slick(index, colour):
    rng = Random(300 + index)
    mask = Image.new('L', (512, 512))
    d = ImageDraw.Draw(mask)
    # A dense puddle with a ragged edge, radial jets and satellite drops.
    d.ellipse((133, 123, 379, 389), 255)
    for i in range(96):
        a = rng.random() * tau
        r = rng.uniform(100, 232)
        x, y = 256 + cos(a) * r, 256 + sin(a) * r
        size = rng.uniform(2, 16) if r > 165 else rng.uniform(16, 48)
        if i % 4 == 0:
            d.line((256, 256, x, y), 255, int(size))
        d.ellipse((x-size, y-size, x+size, y+size), 255)
    mask = mask.resize((128, 128), Image.Resampling.LANCZOS)
    # A broken specular lip on the upper left of each bead.
    rim = ImageChops.subtract(mask, ImageChops.offset(mask, 1, 1))
    image = Image.new('RGB', mask.size, colour)
    image.paste((114, 151, 172), mask=rim)
    image.putalpha(mask.point(lambda n: n * 0.91))
    image.save(ART / f'oil{index}.png')


def debris():
    image = Image.new('RGBA', (128, 128))
    d = ImageDraw.Draw(image)
    for y, colour in [(0, '#ff4931'), (18, '#ffe34c'), (36, '#249aff')]:
        path = [(10, 43+y), (36, 26+y), (64, 53+y), (89, 37+y), (116, 43+y)]
        d.line(path, '#251a23', 18, joint='curve')
        d.line(path, colour, 10, joint='curve')
        d.line([(105, 41+y), (123, 45+y)], '#ffba6b', 8)
    image.save(ART / 'wire.png')

    image = Image.new('RGBA', (128, 128))
    d = ImageDraw.Draw(image)
    d.polygon([(8, 22), (82, 22), (76, 38), (118, 31), (118, 102), (8, 102)],
              '#119069', '#063f36', width=5)
    for x in range(18, 80, 12):
        d.rectangle((x, 88, x+7, 104), '#ffcc5a')
        d.line((x+3, 88, x+3, 72, x+13, 62, x+13, 34), '#93f894', 3)
    for y in range(46, 88, 14):
        d.rectangle((86, y, 108, y+7), '#cfdae1')
        d.rectangle((92, y, 102, y+7), '#253448')
    d.rectangle((32, 39, 71, 74), '#c4d1db')
    d.rectangle((28, 44, 75, 69), '#151d32')
    d.ellipse((33, 49, 39, 55), 'white')
    image.save(ART / 'board.png')


def crash(kind, take):
    metal = kind == 'impact'
    rng = Random(700 * metal + take)
    samples = [0.] * int((0.56 if metal else 0.21) * RATE)
    if metal:
        # A chassis buckling, inharmonic steel modes and two smaller rebounds.
        pitch = (0.86, 1.04, 1.23)[take-1]
        for start, gain in [(0, 1), (rng.uniform(.035, .065), .45), (.117, .22)]:
            offset = int(start * RATE)
            for i in range(len(samples) - offset):
                t = i / RATE
                phase = tau * pitch * t
                thud = 1.6 * sin(phase * 92 + 7 * (1 - exp(-90*t))) * exp(-36*t)
                ring = sum(sin(phase*f) * exp(-t*k) for f, k in
                           [(302, 21), (711, 15), (1639, 12), (2980, 24), (4612, 45)])
                snap = rng.uniform(-1, 1) * exp(-89*t)
                samples[offset+i] += gain * (thud + .32 * ring + 1.5 * snap)
    # Arcing contacts: interrupted, rapidly falling oscillator with noisy edges.
    for pulse in range(6):
        offset = int((.056 * metal + pulse * rng.uniform(.016, .029)) * RATE)
        freq = rng.uniform(1150, 3600)
        decay = rng.uniform(80, 280)
        for i in range(min(int(.055*RATE), len(samples)-offset)):
            t = i / RATE
            buzz = tanh(3 * sin(tau * freq * (t - 6*t*t)))
            samples[offset+i] += (.26 if metal else .65) * exp(-decay*t) * (buzz + rng.uniform(-1, 1))
    pcm = [round(29000 * tanh(s) * min(1, i/18, (len(samples)-1-i)/300))
           for i, s in enumerate(samples)]
    with wave.open(str(AUDIO / f'{kind}{take}.wav'), 'wb') as out:
        out.setparams((1, 2, RATE, 0, 'NONE', 'not compressed'))
        out.writeframes(pack(f'<{len(pcm)}h', *pcm))


if __name__ == '__main__':
    AUDIO.mkdir(parents=True, exist_ok=True)
    debris()
    for index, thickness in ((0, 0.5), (3, 0), (4, 1)):
        oil(thickness).save(ART / f'oil{index}.png')
    for index, colour in enumerate([None, (4, 103, 217), (5, 182, 90)]):
        if colour:
            slick(index, colour)
        crash('impact', index+1)
    for take in (1, 2):
        crash('spark', take)
