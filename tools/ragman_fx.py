"""Generate the robot crash sprites, decals and mono positional sounds (Pillow)."""
from math import cos, exp, sin, tanh, tau
from pathlib import Path
from random import Random
from struct import pack
import wave

from PIL import Image, ImageChops, ImageDraw

GAME = Path(__file__).resolve().parents[1] / 'ftesurf'
ART = GAME / 'models/ragman'
AUDIO = GAME / 'sound/ragman'
RATE = 44100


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


def flatline():
    """Survival ragdoll's death: three monitor beeps, then a long flat tone (cl_survive.qc RS_Fall)."""
    samples = [0.] * int(2.6 * RATE)
    def tone(start, length, gain):
        offset = int(start * RATE)
        for i in range(int(length * RATE)):
            t = i / RATE
            env = min(1, t / .006, (length - t) / .03 if length < 1 else max(0, 1 - max(0, t - length + .6) / .6))
            # A square-ish 950 Hz beep, slightly soft-edged, like a cheap monitor speaker.
            samples[offset+i] += gain * env * tanh(2.2 * sin(tau * 950 * t))
    for k in range(3):
        tone(k * .38, .09, .4)
    tone(1.14, 1.4, .36)
    pcm = [round(26000 * s) for s in samples]
    with wave.open(str(AUDIO / 'flatline.wav'), 'wb') as out:
        out.setparams((1, 2, RATE, 0, 'NONE', 'not compressed'))
        out.writeframes(pack(f'<{len(pcm)}h', *pcm))


# A small robot's vowels: formants (centre Hz, bandwidth, gain), pushed further apart than speech so they
# stay distinct at a 392-523 Hz voice. 'o' is the shipped voice (an "ah" that reads as "ooh" this high).
VOWELS = {
    'o': ((1000, 110, 1.), (1450, 140, .5), (3600, 200, .25)),
    'a': ((1250, 160, 1.), (1900, 180, .7), (3300, 220, .35)),
    'e': ((420, 80, .7), (2900, 200, 1.), (3800, 240, .5)),
}

LOUDNESS = {'o': (1.1, -2.9, 1.9), 'a': (-2.3, .2, .2), 'e': (-.5, .4, .7)}


def scream(f0=392., fscale=1., buzz=.4, wob=(7, .006), glide=0., hold=3, levels=12, path=None, vowel='o', db=0.):
    """Survival ragdoll's panicked fall: a robot "aaah" on one note. cl_survive.qc raises the pitch as he nears the floor.
    The arguments are for auditioning variants (glide: fraction the note rises over the scream); the defaults ship."""
    rate, length = 22050, 2.4
    formants = tuple((c * fscale, bw * fscale, g) for c, bw, g in VOWELS[vowel])
    harmonics = []
    for k in range(1, int(5000 / (f0 * (1 + glide)))):
        f = k * f0
        harmonics.append((k, sum(g / (1 + ((f - c) / bw) ** 2) for c, bw, g in formants) / k ** .3))
    pcm, held = [], 0.
    for i in range(int(length * rate)):
        t = i / rate
        env = min(1, t / .05, (length - t) / .5)
        # A servo's waver (+-0.6% at 7 Hz by default), plus the glide.
        phase = tau * f0 * (t + glide * t * t / (2 * length) + wob[1] * (1 - cos(tau * wob[0] * t)) / (tau * wob[0]))
        v = sum(a * sin(k * phase) for k, a in harmonics)
        v *= 1 - buzz + buzz * (1 if sin(tau * 55 * t) > 0 else -1)     # ring buzz
        if i % hold == 0:
            held = round(tanh(1.6 * v) * levels) / levels                # sample-and-hold steps
        pcm.append(round(14000 * 10 ** (db / 20) * env * held))
    with wave.open(str(path or AUDIO / 'scream.wav'), 'wb') as out:
        out.setparams((1, 2, rate, 0, 'NONE', 'not compressed'))
        out.writeframes(pack(f'<{len(pcm)}h', *pcm))

def ow(take, f0=392., buzz=.4, hold=3, levels=12, path=None, vowel='o', db=0.):
    """Survival ragdoll's "ow" on a hit, in the scream's voice: "ah" sliding to "oo" as the pitch falls.
    Takes start on the same note (it is his voice: cl_survive.qc plays it at the scream's pitch) and differ in
    length and how far they fall, so repeats do not sound the same."""
    rate = 22050
    length, drop = (.34, .3, .4)[take - 1], (.3, .22, .38)[take - 1]
    pcm, held = [], 0.
    for i in range(int(length * rate)):
        t = i / rate
        if vowel == 'o':
            u = min(1, t / (length * .75))                                 # ah -> oo
            formants = ((1000 - 560 * u, 110, 1.), (1450 - 550 * u, 140, .5), (3600 - 1000 * u, 200, .2))
        else:
            formants = VOWELS[vowel]                                       # "ah!", "eee!": the vowel held
        env = min(1, t / .008, (length - t) / .08) * (1 - .45 * t / length)
        phase = tau * f0 * (t - drop * t * t / (2 * length))
        f = f0 * (1 - drop * t / length)
        v = 0.
        for k in range(1, int(5000 / f0)):
            v += sum(g / (1 + ((k * f - c) / bw) ** 2) for c, bw, g in formants) / k ** .3 * sin(k * phase)
        v *= 1 - buzz + buzz * (1 if sin(tau * 55 * t) > 0 else -1)
        if i % hold == 0:
            held = round(tanh(1.6 * v) * levels) / levels
        pcm.append(round(14000 * 10 ** (db / 20) * env * held))
    with wave.open(str(path or AUDIO / f'ow{take}.wav'), 'wb') as out:
        out.setparams((1, 2, rate, 0, 'NONE', 'not compressed'))
        out.writeframes(pack(f'<{len(pcm)}h', *pcm))


if __name__ == '__main__':
    AUDIO.mkdir(parents=True, exist_ok=True)
    debris()
    for index, colour in enumerate([(6, 8, 13), (4, 103, 217), (5, 182, 90)]):
        slick(index, colour)
        crash('impact', index+1)
    for take in (1, 2):
        crash('spark', take)
    flatline()
    # Two screams, one picked per fall (cl_survive.qc RS_Scream): smooth, and smooth with a siren's deep waver.
    # Gains bring each to 76 dB(A) (A-weighted RMS of the sounding part, measured 2026-12-16): ears favour
    # 2-4 kHz, where "eee" lives, so equal RMS is not equal loudness. Keys: vowel -> (smooth, siren, hits).
    for vowel, (smooth, siren, hits) in LOUDNESS.items():
        if vowel != 'o':
            continue   # 'a' and 'e' are auditioned, not shipped yet
        scream(buzz=0., levels=40, hold=1, path=AUDIO / 'scream1.wav', vowel=vowel, db=smooth)
        scream(f0=523., wob=(4.5, .08), buzz=0., levels=40, hold=1, path=AUDIO / 'scream2.wav', vowel=vowel, db=siren)
        for take in (1, 2, 3):
            ow(take, buzz=0., levels=40, hold=1, vowel=vowel, db=hits)
