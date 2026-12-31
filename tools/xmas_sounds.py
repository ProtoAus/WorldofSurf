#!/usr/bin/env python3
"""xmas_sounds.py -- original synthesized sound effects for World of Surf Christmas mode (P2287).

Everything here is synthesized from numpy oscillators and seeded noise; no recordings, samples,
downloads or TTS voices are used. Re-running the script reproduces the same audio (fixed seeds).

Outputs (game paths are ftesurf/sound/christmas/...):
  out/christmas/sleigh1.ogg .. sleigh3.ogg     passing sleigh bells, mono, 6-12 s
  out/christmas/hohoho1.ogg .. hohoho3.ogg     distant Santa "ho ho ho", mono, 2-4 s
  out/christmas/snowstep1.wav .. snowstep8.wav snow crunch footsteps, mono 16-bit 44.1 kHz, < 0.35 s
  out/christmas/unlock.ogg                     "item unlocked" chime with bells, mono, 1.5-3 s
  spectrograms/*.png                           sanity-check spectrograms of the decoded files

Usage:  python3 xmas_sounds.py [--no-spectrograms]
Needs:  numpy, ffmpeg with libvorbis and libsoxr. Oggs are synthesized at 48 kHz and resampled
        to 44.1 kHz by ffmpeg (soxr); the steps are synthesized directly at 44.1 kHz.
"""
import os

os.environ.setdefault("OPENBLAS_NUM_THREADS", "1")
os.environ.setdefault("OMP_NUM_THREADS", "1")

import argparse
import json
import math
import struct
import subprocess
import sys
import wave
import zlib

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
OUT_DIR = os.path.join(HERE, "out", "christmas")
SPEC_DIR = os.path.join(HERE, "spectrograms")
FS = 48000          # synthesis rate of the .ogg sounds
FS_STEP = 44100     # snow steps: synthesized at the output rate
FS_OUT = 44100
TWO_PI = 2.0 * math.pi


# ----------------------------------------------------------------------------------------------
# Small DSP toolkit (numpy only; IIR filters run as plain Python loops, fine for a few seconds)
# ----------------------------------------------------------------------------------------------

def dbfs(v):
    return 20.0 * math.log10(max(float(v), 1e-12))


def rms(x):
    return float(np.sqrt(np.mean(np.square(x)))) if len(x) else 0.0


def biquad(x, c):
    """Direct form II transposed biquad; c = (b0, b1, b2, a1, a2) with a0 = 1."""
    b0, b1, b2, a1, a2 = c
    out = [0.0] * len(x)
    z1 = z2 = 0.0
    for i, xi in enumerate(x.tolist()):
        yi = b0 * xi + z1
        z1 = b1 * xi - a1 * yi + z2
        z2 = b2 * xi - a2 * yi
        out[i] = yi
    return np.asarray(out)


def rbj(kind, f0, fs, q=0.7071, gain_db=0.0):
    """RBJ audio-EQ-cookbook biquad coefficients."""
    w0 = TWO_PI * f0 / fs
    cw, sw = math.cos(w0), math.sin(w0)
    alpha = sw / (2.0 * q)
    if kind == "lp":
        b = [(1 - cw) / 2, 1 - cw, (1 - cw) / 2]
        a = [1 + alpha, -2 * cw, 1 - alpha]
    elif kind == "hp":
        b = [(1 + cw) / 2, -(1 + cw), (1 + cw) / 2]
        a = [1 + alpha, -2 * cw, 1 - alpha]
    elif kind == "bp":  # 0 dB peak gain
        b = [alpha, 0.0, -alpha]
        a = [1 + alpha, -2 * cw, 1 - alpha]
    elif kind == "hs":  # high shelf, shelf slope 1
        A = 10 ** (gain_db / 40.0)
        sa = math.sqrt(A)
        al = sw / 2.0 * math.sqrt(2.0)
        b = [A * ((A + 1) + (A - 1) * cw + 2 * sa * al),
             -2 * A * ((A - 1) + (A + 1) * cw),
             A * ((A + 1) + (A - 1) * cw - 2 * sa * al)]
        a = [(A + 1) - (A - 1) * cw + 2 * sa * al,
             2 * ((A - 1) - (A + 1) * cw),
             (A + 1) - (A - 1) * cw - 2 * sa * al]
    else:
        raise ValueError(kind)
    return (b[0] / a[0], b[1] / a[0], b[2] / a[0], a[1] / a[0], a[2] / a[0])


def lowpass(x, f, fs, q=0.7071):
    return biquad(x, rbj("lp", f, fs, q))


def highpass(x, f, fs, q=0.7071):
    return biquad(x, rbj("hp", f, fs, q))


def bandpass(x, f, fs, q):
    return biquad(x, rbj("bp", f, fs, q))


def highshelf(x, f, fs, gain_db):
    return biquad(x, rbj("hs", f, fs, gain_db=gain_db))


def onepole_lp(x, fc, fs):
    a = 1.0 - math.exp(-TWO_PI * fc / fs)
    out = [0.0] * len(x)
    y = 0.0
    for i, xi in enumerate(x.tolist()):
        y += a * (xi - y)
        out[i] = y
    return np.asarray(out)


def resonator_tv(x, F, BW, fs):
    """Klatt-style 2-pole resonator (unity gain at DC) with per-sample frequency/bandwidth."""
    T = 1.0 / fs
    C = -np.exp(-TWO_PI * BW * T)
    B = 2.0 * np.exp(-math.pi * BW * T) * np.cos(TWO_PI * F * T)
    A = 1.0 - B - C
    out = [0.0] * len(x)
    y1 = y2 = 0.0
    for i, (xi, a, b, c) in enumerate(zip(x.tolist(), A.tolist(), B.tolist(), C.tolist())):
        y = a * xi + b * y1 + c * y2
        y2 = y1
        y1 = y
        out[i] = y
    return np.asarray(out)


def fft_convolve(x, h):
    n = len(x) + len(h) - 1
    nfft = 1 << (n - 1).bit_length()
    return np.fft.irfft(np.fft.rfft(x, nfft) * np.fft.rfft(h, nfft), nfft)[:n]


def smooth_noise(rng, n, fs, fc):
    """Unit-variance Gaussian noise band-limited to ~fc (for jitter / shimmer / drift)."""
    w = rng.standard_normal(n)
    X = np.fft.rfft(w)
    f = np.fft.rfftfreq(n, 1.0 / fs)
    X *= np.exp(-0.5 * (f / fc) ** 2)
    y = np.fft.irfft(X, n)
    return y / (y.std() + 1e-12)


def fade(x, fs, t_in, t_out):
    """Raised-cosine fades; first and last samples become exactly 0."""
    n_in, n_out = int(t_in * fs), int(t_out * fs)
    if n_in > 0:
        x[:n_in] *= 0.5 - 0.5 * np.cos(np.pi * np.arange(n_in) / n_in)
    if n_out > 0:
        x[-n_out:] *= 0.5 + 0.5 * np.cos(np.pi * (np.arange(n_out) + 1) / n_out)
    return x


def seg_env(t, keys):
    """Cosine-interpolated envelope through sorted (time, value) keyframes."""
    kt = np.array([k[0] for k in keys], dtype=float)
    kv = np.array([k[1] for k in keys], dtype=float)
    if np.any(np.diff(kt) <= 0):
        raise ValueError("keyframes must be strictly increasing")
    idx = np.clip(np.searchsorted(kt, t, side="right") - 1, 0, len(kt) - 2)
    t0, t1 = kt[idx], kt[idx + 1]
    u = np.clip((t - t0) / (t1 - t0), 0.0, 1.0)
    out = kv[idx] + (kv[idx + 1] - kv[idx]) * (0.5 - 0.5 * np.cos(np.pi * u))
    out = np.where(t < kt[0], kv[0], out)
    return np.where(t > kt[-1], kv[-1], out)


def make_ir(rng, fs, t60_low, t60_high, length, predelay, n_early=6, early_span=(0.008, 0.06),
            early_frac=0.25, lp_fc=None, buildup=0.015):
    """Synthetic room/outdoor impulse response, unit energy.

    Late part: Gaussian noise split into octave bands (125 Hz..16 kHz, triangular partition on a
    log-frequency axis), each band decaying with its own T60 (low bands t60_low, >= 8 kHz
    t60_high), with a short density build-up. Early part: a few smeared discrete reflections.
    """
    n = int(length * fs)
    t = np.arange(n) / fs
    X = np.fft.rfft(rng.standard_normal(n))
    f = np.fft.rfftfreq(n, 1.0 / fs)
    centers = np.array([125.0, 250, 500, 1000, 2000, 4000, 8000, 16000])
    lc = np.log2(centers)
    lf = np.log2(np.maximum(f, 1.0))
    t60 = np.interp(lc, [math.log2(250.0), math.log2(8000.0)], [t60_low, t60_high])
    eye = np.eye(len(centers))
    late = np.zeros(n)
    for k in range(len(centers)):
        w = np.interp(lf, lc, eye[k])
        late += np.fft.irfft(X * w, n) * np.exp(-6.9078 * t / t60[k])
    late *= 1.0 - np.exp(-t / buildup)
    if lp_fc:
        L = np.fft.rfft(late)
        L /= np.sqrt(1.0 + (f / lp_fc) ** 2)
        late = np.fft.irfft(L, n)
    late /= math.sqrt(np.sum(late ** 2))
    early = np.zeros(n)
    taps = np.sort(rng.uniform(early_span[0], early_span[1], n_early))
    for i, d in enumerate(taps):
        g = rng.uniform(0.5, 1.0) * (1.0 - 0.6 * i / n_early)
        early[int(d * fs)] += g * (1.0 if rng.random() < 0.8 else -1.0)
    ker = np.hanning(11)
    early = np.convolve(early, ker / ker.sum(), mode="same")
    early /= math.sqrt(np.sum(early ** 2))
    ir = math.sqrt(1.0 - early_frac) * late + math.sqrt(early_frac) * early
    ir = np.concatenate([np.zeros(int(predelay * fs)), ir])
    return ir / math.sqrt(np.sum(ir ** 2))


def normalize_peak(x, target_db):
    return x * (10 ** (target_db / 20.0) / (np.max(np.abs(x)) + 1e-12))


# ----------------------------------------------------------------------------------------------
# Jingle bells (shared by the sleighs and the unlock sparkle)
# ----------------------------------------------------------------------------------------------

BELL_RATIOS = np.array([1.0, 2.3, 3.9, 5.4, 6.8])
BELL_WEIGHTS = np.array([1.0, 0.75, 0.5, 0.32, 0.2])


class Bells:
    """A set of small jingle bells. Each bell: 5 inharmonic partials (ratios ~1/2.3/3.9/5.4/6.8,
    each split into a slightly detuned doublet that beats), fundamental between f_lo and f_hi,
    exponential decays (higher partials decay faster)."""

    def __init__(self, rng, n, f_lo, f_hi, tau_lo, tau_hi):
        self.n = n
        self.f0 = np.exp(rng.uniform(math.log(f_lo), math.log(f_hi), n))
        r = BELL_RATIOS * (1.0 + rng.normal(0.0, 0.02, (n, 5)))
        r[:, 0] = 1.0
        self.ratios = r
        self.tau = rng.uniform(tau_lo, tau_hi, n)
        self.split = rng.uniform(0.0015, 0.006, (n, 5))
        self.weights = BELL_WEIGHTS * rng.uniform(0.6, 1.4, (n, 5))

    def strike(self, out, fs, t0, b, amp, rng, pitch=1.0, dist=0.0, click=0.12):
        i0 = int(t0 * fs)
        if i0 >= len(out) or amp <= 0:
            return
        f = self.f0[b] * self.ratios[b] * pitch
        tau = self.tau[b] * self.ratios[b] ** -0.6
        a = amp * self.weights[b] * rng.uniform(0.35, 1.0, 5)   # where the pellet hits
        a *= np.clip((19000.0 - f) / 4000.0, 0.0, 1.0)         # stay well below Nyquist
        if dist > 0:                                            # air absorption, ~0.1 dB/m @ 8 kHz
            a *= 10 ** (-0.1 * (f / 8000.0) ** 1.7 * dist / 20.0)
        for fk, tk, ak, sk in zip(f, tau, a, self.split[b]):
            if ak < 1e-6:
                continue
            L = min(int(6.0 * tk * fs), len(out) - i0)
            if L <= 8:
                continue
            tt = np.arange(L) / fs
            seg = ak * np.exp(-tt / tk) * (np.sin(TWO_PI * fk * tt)
                                          + 0.55 * np.sin(TWO_PI * fk * (1.0 + sk) * tt))
            nt = max(L // 10, 2)
            seg[-nt:] *= 0.5 + 0.5 * np.cos(np.pi * (np.arange(nt) + 1) / nt)
            out[i0:i0 + L] += seg
        # tiny pellet click: ~1 ms of differentiated decaying noise
        nc = min(int(rng.uniform(0.0006, 0.0015) * fs), len(out) - i0)
        if nc > 2 and click > 0:
            c = rng.standard_normal(nc) * np.exp(-np.arange(nc) / (0.0003 * fs))
            c = np.diff(c, prepend=0.0)
            c[-1] = 0.0
            ca = click * amp * (10 ** (-0.1 * 1.6 ** 1.7 * dist / 20.0) if dist > 0 else 1.0)
            out[i0:i0 + nc] += ca * c

    def shake(self, out, fs, t0, amp, rng, n_strikes, spread, pitch=1.0, dist=0.0):
        """One shake: n_strikes from random bells within `spread` seconds (front-loaded)."""
        tt = t0 + spread * np.sort(rng.beta(1.3, 2.4, n_strikes))
        aa = amp * rng.lognormal(0.0, 0.3, n_strikes) * np.exp(-0.9 * (tt - t0) / spread)
        bb = rng.integers(0, self.n, n_strikes)
        for ts, b, a in zip(tt, bb, aa):
            self.strike(out, fs, float(ts), int(b), float(a), rng, pitch=pitch, dist=dist)


# ----------------------------------------------------------------------------------------------
# 1. Passing sleigh
# ----------------------------------------------------------------------------------------------

SLEIGHS = [
    # rate = shakes per second (trot), swing = long/short alternation, pattern = accents,
    # bells = (count, f_lo, f_hi, tau_lo, tau_hi), d0 = closest distance (m), speed (m/s)
    dict(name="sleigh1", seed=1101, dur=9.0, rate=2.3, swing=0.06, jitter=0.035,
         pattern=[1.0, 0.72], toss=0.08, bells=(16, 3000, 5600, 0.07, 0.18),
         n_strikes=(8, 16), spread=(0.030, 0.055), bg_rate=14, bg_amp=0.22,
         d0=14.0, speed=4.5, t60=(1.2, 0.6), wet=0.5, fades=(1.8, 2.0)),
    dict(name="sleigh2", seed=2202, dur=11.5, rate=2.0, swing=0.03, jitter=0.04,
         pattern=[1.0, 0.62, 0.85, 0.6], toss=0.06, bells=(22, 2600, 5000, 0.10, 0.24),
         n_strikes=(10, 20), spread=(0.035, 0.060), bg_rate=18, bg_amp=0.22,
         d0=18.0, speed=4.0, t60=(1.5, 0.7), wet=0.62, fades=(2.4, 2.6)),
    dict(name="sleigh3", seed=3303, dur=7.0, rate=2.6, swing=0.12, jitter=0.03,
         pattern=[0.7, 1.0], toss=0.10, bells=(12, 3800, 6000, 0.06, 0.14),
         n_strikes=(8, 14), spread=(0.030, 0.045), bg_rate=10, bg_amp=0.20,
         d0=10.0, speed=5.5, t60=(1.0, 0.5), wet=0.45, fades=(1.5, 1.7)),
]


def make_sleigh(p):
    rng = np.random.default_rng(p["seed"])
    fs = FS
    n = int(p["dur"] * fs)
    src = np.zeros(n)
    bells = Bells(rng, *p["bells"])
    tc = p["dur"] * rng.uniform(0.45, 0.55)      # moment of closest approach
    c_sound = 343.0

    def geometry(t):
        x = p["speed"] * (t - tc)
        r = math.hypot(p["d0"], x)
        v_toward = -p["speed"] * x / r           # > 0 while approaching
        return r, c_sound / (c_sound - v_toward)  # distance, Doppler factor

    # trot: shakes with swing, timing jitter and a slow tempo wander
    period = 1.0 / p["rate"]
    wander_phase = rng.uniform(0, TWO_PI)
    shakes, t, k = [], 0.22 + rng.uniform(0.0, 0.12), 0
    while t < p["dur"] - 0.3:
        shakes.append((t, k))
        side = 1.0 if k % 2 == 0 else -1.0
        wander = 1.0 + 0.04 * math.sin(TWO_PI * t / 5.5 + wander_phase)
        t += period * wander * (1.0 + p["swing"] * side) * (1.0 + rng.normal(0.0, p["jitter"]))
        k += 1

    strikes = []
    lo, hi = p["n_strikes"]
    for s, k in shakes:
        acc = p["pattern"][k % len(p["pattern"])] * rng.uniform(0.85, 1.15)
        if rng.random() < p["toss"]:
            acc *= 1.35                           # the horse tosses its head
        m = int(np.clip(round(rng.integers(lo, hi + 1) * (0.75 + 0.25 * acc)), lo, hi))
        D = rng.uniform(*p["spread"])
        tt = s + D * np.sort(rng.beta(1.3, 2.4, m))
        aa = acc * rng.lognormal(0.0, 0.3, m) * np.exp(-0.9 * (tt - s) / D)
        strikes += list(zip(tt, rng.integers(0, bells.n, m), aa))
        r = int(rng.integers(2, 6))               # pellets settling after the shake
        tt = s + D + rng.uniform(0.01, 0.13, r)
        strikes += list(zip(tt, rng.integers(0, bells.n, r), acc * 0.3 * rng.lognormal(0.0, 0.3, r)))
    m = int(rng.poisson(p["bg_rate"] * p["dur"]))  # bells never quite stop between steps
    tt = rng.uniform(0.1, p["dur"] - 0.1, m)
    strikes += list(zip(tt, rng.integers(0, bells.n, m), p["bg_amp"] * rng.lognormal(0.0, 0.35, m)))

    for ts, b, a in strikes:
        r, dop = geometry(float(ts))
        bells.strike(src, fs, float(ts), int(b), float(a), rng, pitch=dop, dist=r)

    # direct sound ~ 1/r; the room/air sound falls off more slowly
    tt = np.arange(n) / fs
    rr = np.hypot(p["d0"], p["speed"] * (tt - tc))
    g_dir = p["d0"] / rr
    ir = make_ir(rng, fs, p["t60"][0], p["t60"][1], length=p["t60"][0] * 1.1, predelay=0.012,
                 n_early=6, early_span=(0.010, 0.07), early_frac=0.2, lp_fc=6000.0)
    wet = fft_convolve(src * np.sqrt(g_dir), ir)[:n]
    y = src * g_dir + p["wet"] * wet
    y = onepole_lp(y, 7000.0, fs)                # gentle distance low-pass
    y = highpass(y, 150.0, fs)
    fade(y, fs, *p["fades"])
    return y


# ----------------------------------------------------------------------------------------------
# 2. Distant "ho ho ho" (source-filter formant synthesis + big outdoor reverb)
# ----------------------------------------------------------------------------------------------

HOHOHO = [
    # f0 = base pitch (Hz); pitch = per-syllable pitch ratio; h/v = aspiration / vowel seconds;
    # gaps between syllables; amp per syllable; fscale = formant scale (bigger man < 1)
    dict(name="hohoho1", seed=4101, f0=100.0, pitch=[1.12, 1.0, 0.90], h=[0.095, 0.075, 0.075],
         v=[0.26, 0.22, 0.30], gaps=[0.085, 0.09], amp=[1.0, 0.74, 0.66], fscale=0.96,
         t60=1.9, wet=0.5, predelay=0.035, file=3.4),
    dict(name="hohoho2", seed=4202, f0=90.0, pitch=[1.10, 1.0, 0.88], h=[0.11, 0.085, 0.085],
         v=[0.30, 0.25, 0.36], gaps=[0.10, 0.11], amp=[1.0, 0.70, 0.64], fscale=0.93,
         t60=2.5, wet=0.62, predelay=0.05, file=3.9),
    dict(name="hohoho3", seed=4303, f0=108.0, pitch=[1.13, 1.02, 0.92], h=[0.085, 0.065, 0.07],
         v=[0.22, 0.19, 0.26], gaps=[0.07, 0.075], amp=[1.0, 0.78, 0.70], fscale=0.98,
         t60=1.6, wet=0.42, predelay=0.025, file=2.9),
]

# /o/ -> slight /ou/ offglide: (start, steady, end) of each syllable, Hz before fscale
FORMANT_KEYS = [(520.0, 480.0, 410.0), (900.0, 860.0, 770.0), (2650.0, 2600.0, 2550.0),
                (3350.0, 3350.0, 3350.0), (3850.0, 3850.0, 3850.0)]
BW_VOICED = [80.0, 90.0, 120.0, 200.0, 260.0]
BW_ASPIRATED = [220.0, 160.0, 200.0, 260.0, 300.0]   # open glottis -> wider, weaker formants


def glottal_flow(ph, op, cp):
    """Rosenberg glottal flow pulse: opening (raised cosine) then closing (quarter cosine)."""
    return np.where(ph < op, 0.5 * (1.0 - np.cos(np.pi * ph / op)),
                    np.where(ph < op + cp, np.cos(0.5 * np.pi * (ph - op) / cp), 0.0))


def make_hohoho(p):
    rng = np.random.default_rng(p["seed"])
    fs = FS
    lead = 0.06
    onsets, t = [], lead
    for i in range(3):
        onsets.append(t)
        t += p["h"][i] + p["v"][i] + (p["gaps"][i] if i < 2 else 0.0)
    dry_len = t + 0.12
    n = int(dry_len * fs)
    tt = np.arange(n) / fs

    # --- per-syllable envelopes, pitch contour and formant keyframes ---
    vkeys, vshape_keys, akeys = [(0.0, 0.0)], [(0.0, 0.0)], [(0.0, 0.0)]
    fkeys = [[] for _ in FORMANT_KEYS]
    f0 = np.full(n, np.nan)
    for i, T in enumerate(onsets):
        H, V, A = p["h"][i], p["v"][i], p["amp"][i]
        von, vend = T + 0.55 * H, T + H + V
        vpk = von + 0.045
        rel = vend - 0.085
        mid = vpk + 0.45 * (rel - vpk)
        shape = [(von, 0.0), (vpk, 1.0), (mid, 0.72), (rel, 0.62), (vend, 0.0)]
        vshape_keys += shape
        vkeys += [(k, v * A) for k, v in shape]           # punchy "belly" onset, then sag
        akeys += [(T, 0.0), (T + 0.03, A), (T + 0.55 * H, 0.95 * A), (T + H + 0.03, 0.05 * A),
                  (vend - 0.10, 0.04 * A), (vend - 0.03, 0.14 * A), (vend + 0.05, 0.0)]
        for j, (fa, fb, fc) in enumerate(FORMANT_KEYS):
            fkeys[j] += [(T, fa), (T + H + 0.35 * V, fb), (vend, fc)]
        sl = (tt >= T) & (tt <= vend)
        u = (tt[sl] - T) / (vend - T)
        contour = 1.0 + 0.05 * (1.0 - np.exp(-u / 0.12)) - 0.12 * u ** 1.4
        if i == 2:
            contour -= 0.05 * u ** 2                       # the last "ho" falls further
        f0[sl] = p["f0"] * p["pitch"][i] * contour
    end = dry_len - 0.001
    vkeys.append((end, 0.0))
    vshape_keys.append((end, 0.0))
    akeys.append((end, 0.0))
    voi = seg_env(tt, vkeys)
    breathy = 1.0 - np.clip(seg_env(tt, vshape_keys), 0.0, 1.0)
    asp = seg_env(tt, akeys)
    ok = ~np.isnan(f0)
    f0 = np.interp(tt, tt[ok], f0[ok])
    # jitter, slight vibrato and drift
    f0 *= (1.0 + 0.003 * smooth_noise(rng, n, fs, 12.0)
           + 0.005 * np.sin(TWO_PI * 5.3 * tt + rng.uniform(0, TWO_PI)))

    # --- glottal source (flow derivative, includes lip radiation), breathier at the edges ---
    phase = np.cumsum(f0 / fs)
    ph = np.mod(phase, 1.0)
    pulse = np.floor(phase)
    op = 0.42 + 0.10 * breathy
    cp = 0.11 + 0.14 * breathy
    g = glottal_flow(ph, op, cp)
    shimmer = 1.0 + 0.05 * smooth_noise(rng, n, fs, 40.0)
    rough = 1.0 + 0.025 * np.where(pulse % 2 == 0, 1.0, -1.0)  # faint chest-voice roughness
    src_v = np.diff(g, prepend=0.0) * voi * shimmer * rough
    noise = highpass(rng.standard_normal(n), 400.0, fs)
    src_a = noise * (asp + 0.04 * voi * (0.3 + 0.7 * g))      # /h/ + breath riding on the voice

    # --- vocal tract: cascade of 5 time-varying resonators ---
    s = p["fscale"]
    out_v, out_a = src_v, src_a
    for j in range(len(FORMANT_KEYS)):
        F = seg_env(tt, fkeys[j]) * s
        out_v = resonator_tv(out_v, F, np.full(n, BW_VOICED[j]), fs)
        out_a = resonator_tv(out_a, F, np.full(n, BW_ASPIRATED[j]), fs)
    # level the /h/ about 8 dB under the first vowel's peak
    T0, H0 = onsets[0], p["h"][0]
    hwin = (tt > T0 + 0.01) & (tt < T0 + 0.55 * H0)
    von0 = T0 + 0.55 * H0
    vwin = (tt > von0 + 0.03) & (tt < von0 + 0.15)
    a_gain = (rms(out_v[vwin]) / max(rms(out_a[hwin]), 1e-12)) * 10 ** (-8.0 / 20.0)
    dry = out_v + a_gain * out_a
    dry = highpass(dry, 70.0, fs)
    dry = lowpass(dry, 3600.0, fs)                 # far away: no presence/sibilance
    dry /= np.max(np.abs(dry))

    # --- distance: big outdoor/hall reverb, direct sound about level with the reverb ---
    nf = int(p["file"] * fs)
    ir = make_ir(rng, fs, p["t60"], p["t60"] * 0.45, length=min(p["t60"], p["file"] - 0.2),
                 predelay=p["predelay"], n_early=8, early_span=(0.015, 0.09), early_frac=0.25,
                 lp_fc=4000.0, buildup=0.02)
    wet = fft_convolve(highpass(dry, 180.0, fs), ir)   # no low-frequency mud in the tail
    y = np.zeros(nf)
    y[:min(n, nf)] += dry[:nf]
    y += p["wet"] * wet[:nf] if len(wet) >= nf else np.pad(p["wet"] * wet, (0, nf - len(wet)))
    y = lowpass(y, 4000.0, fs)
    fade(y, fs, 0.005, 0.7)
    return y


# ----------------------------------------------------------------------------------------------
# 3. Snow footsteps (44.1 kHz, 16-bit)
# ----------------------------------------------------------------------------------------------

# len s, R = peak crackle rate (1/s), f_lo/f_hi = crackle band, gap = heel->toe, toe = toe lobe
# weight, ta1/ta2 = lobe peak times, thump = low thump level, grains = crunch grain count,
# gcf = grain resonance centre (Hz)
STEPS = [
    dict(len=0.24, R=4500, f_lo=1000, f_hi=5200, gap=0.075, toe=0.60, ta1=0.022, ta2=0.030, thump=0.45, grains=10, gcf=2000),
    dict(len=0.28, R=6000, f_lo=1100, f_hi=5800, gap=0.090, toe=0.70, ta1=0.025, ta2=0.035, thump=0.40, grains=14, gcf=2300),
    dict(len=0.20, R=3500, f_lo=900, f_hi=4600, gap=0.060, toe=0.50, ta1=0.018, ta2=0.026, thump=0.55, grains=8, gcf=1700),
    dict(len=0.30, R=7000, f_lo=1200, f_hi=6200, gap=0.100, toe=0.80, ta1=0.028, ta2=0.038, thump=0.35, grains=16, gcf=2600),
    dict(len=0.22, R=5000, f_lo=950, f_hi=5000, gap=0.070, toe=0.55, ta1=0.020, ta2=0.028, thump=0.50, grains=9, gcf=1900),
    dict(len=0.26, R=4000, f_lo=1050, f_hi=5500, gap=0.085, toe=0.65, ta1=0.024, ta2=0.032, thump=0.45, grains=12, gcf=2200),
    dict(len=0.32, R=5500, f_lo=1150, f_hi=6000, gap=0.110, toe=0.75, ta1=0.027, ta2=0.040, thump=0.38, grains=15, gcf=2450),
    dict(len=0.21, R=3000, f_lo=850, f_hi=4400, gap=0.065, toe=0.45, ta1=0.019, ta2=0.027, thump=0.60, grains=7, gcf=1600),
]


def make_snowstep(p, seed):
    rng = np.random.default_rng(seed)
    fs = FS_STEP
    n = int(p["len"] * fs)
    t = np.arange(n) / fs

    def lobe(t0, ta):
        x = np.clip((t - t0) / ta, 0.0, None)
        return x * np.exp(1.0 - x)

    shape = lobe(0.002, p["ta1"]) + p["toe"] * lobe(p["gap"], p["ta2"])
    # crackles: sparse impulses (Poisson, rate follows heel + toe lobes), each a tiny noise burst
    hits = rng.random(n) < p["R"] * shape / fs
    amps = np.minimum(rng.lognormal(0.0, 0.5, n), 2.5) * np.where(rng.random(n) < 0.5, -1.0, 1.0)
    imp = hits * amps * np.exp(-t / 0.12)
    which = rng.integers(0, 3, n)
    cr = np.zeros(n)
    for k in range(3):
        kl = int(rng.uniform(0.0003, 0.0008) * fs)
        ker = rng.standard_normal(kl) * np.exp(-np.arange(kl) / (0.00015 * fs))
        cr += np.convolve(imp * (which == k), ker)[:n]
    cr = highpass(cr, p["f_lo"], fs)
    cr = lowpass(lowpass(cr, p["f_hi"], fs), p["f_hi"] * 1.1, fs)
    cr /= np.max(np.abs(cr))
    # crunch grains: short resonant noise bursts (the squeaky "crunch" body)
    cdf = np.cumsum(shape)
    cdf /= cdf[-1]
    gr = np.zeros(n)
    for _ in range(p["grains"]):
        i0 = int(np.searchsorted(cdf, rng.random()))
        gl = min(int(rng.uniform(0.003, 0.009) * fs), n - i0)
        if gl < 16:
            continue
        b = rng.standard_normal(gl) * np.exp(-np.arange(gl) / (gl / 3.0))
        b = bandpass(b, p["gcf"] * rng.uniform(0.75, 1.35), fs, rng.uniform(2.5, 4.0))
        gr[i0:i0 + gl] += rng.uniform(0.4, 0.9) * b
    gr = lowpass(gr, p["f_hi"], fs)
    gr /= max(np.max(np.abs(gr)), 1e-12)
    # soft low thump: falling sine 150 -> 80 Hz plus a little low-passed noise
    f = 80.0 + 70.0 * np.exp(-t / 0.03)
    env = np.exp(-t / rng.uniform(0.025, 0.04))
    na = int(0.003 * fs)
    env[:na] *= 0.5 - 0.5 * np.cos(np.pi * np.arange(na) / na)
    th = np.sin(np.cumsum(TWO_PI * f / fs)) * env
    ln = lowpass(rng.standard_normal(n), 300.0, fs)
    th += 0.25 * ln / ln.std() * env
    th /= np.max(np.abs(th))
    y = cr + 0.55 * gr + p["thump"] * th
    y = highpass(y, 35.0, fs)
    fade(y, fs, 0.0005, 0.015)
    # peaks at -6 dBFS, but no step louder than -21 dBFS RMS over its first 120 ms (even mix)
    y = normalize_peak(y, -6.0)
    body = dbfs(rms(y[:int(0.12 * fs)]))
    return y * 10 ** (min(0.0, -21.0 - body) / 20.0)


# ----------------------------------------------------------------------------------------------
# 4. Item-unlocked chime
# ----------------------------------------------------------------------------------------------

# celesta/glockenspiel-like partials: (ratio, amplitude, decay relative to the fundamental's)
CHIME_PARTIALS = [(1.0, 1.0, 1.0), (2.0, 0.10, 0.35), (2.76, 0.20, 0.18), (5.40, 0.08, 0.08),
                  (8.93, 0.035, 0.04)]


def chime(out, fs, t0, f, amp, rng, tau1=None):
    i0 = int(t0 * fs)
    tau1 = 1.0 * (1046.5 / f) ** 0.5 if tau1 is None else tau1
    L = min(int(min(6.0 * tau1, 2.5) * fs), len(out) - i0)
    tt = np.arange(L) / fs
    sig = np.zeros(L)
    for ratio, a, td in CHIME_PARTIALS:
        fk = f * ratio
        a *= np.clip((18000.0 - fk) / 3000.0, 0.0, 1.0)
        if a <= 0:
            continue
        sig += a * np.exp(-tt / (tau1 * td)) * np.sin(TWO_PI * fk * tt)
    sig += 0.3 * np.exp(-tt / (tau1 * 1.1)) * np.sin(TWO_PI * f * 1.0018 * tt)   # slow beat
    na = int(0.0012 * fs)
    sig[:na] *= 0.5 - 0.5 * np.cos(np.pi * np.arange(na) / na)
    nm = int(0.002 * fs)                                                       # soft mallet tick
    m = bandpass(rng.standard_normal(nm) * np.exp(-np.arange(nm) / (0.0005 * fs)), 5000.0, fs, 1.0)
    sig[:nm] += 0.05 * m
    nt = L // 8
    sig[-nt:] *= 0.5 + 0.5 * np.cos(np.pi * (np.arange(nt) + 1) / nt)
    out[i0:i0 + L] += amp * sig


def make_unlock():
    rng = np.random.default_rng(5505)
    fs = FS
    dur = 2.6
    n = int(dur * fs)
    y = np.zeros(n)
    notes = [1046.50, 1318.51, 1567.98, 2093.00, 2637.02, 3135.96]   # C6 E6 G6 C7 E7 G7
    times = 0.02 + np.cumsum([0.0, 0.085, 0.080, 0.075, 0.070, 0.065])
    for f, t0, v in zip(notes, times, np.linspace(0.72, 1.0, len(notes))):
        chime(y, fs, float(t0), f, v * (1046.5 / f) ** 0.3, rng)
    top = float(times[-1])
    # soft chord bloom under the top note
    for f in (2093.00, 2637.02, 3135.96):
        chime(y, fs, top + 0.10, f, 0.22 * (1046.5 / f) ** 0.3, rng, tau1=0.9)
    # sparkle of tiny jingle bells
    bells = Bells(rng, 10, 4500, 7000, 0.05, 0.12)
    sparkle = np.zeros(n)
    bells.shake(sparkle, fs, top + 0.03, 1.0, rng, 14, 0.05)
    bells.shake(sparkle, fs, top + 0.23, 0.6, rng, 9, 0.04)
    y += 0.3 * sparkle / np.max(np.abs(sparkle)) * np.max(np.abs(y))
    # shimmer tail: high twinkles thinning out
    tw_notes = [2093.00, 2637.02, 3135.96, 4186.01, 5274.04, 6271.93]
    u = np.sort(rng.random(22))
    for k, uk in enumerate(u):
        t0 = 0.42 + 1.6 * uk ** 1.6
        f = tw_notes[int(rng.integers(0, len(tw_notes)))]
        a = 0.10 * (1.0 - (t0 - 0.42) / 1.8) ** 1.5 * rng.uniform(0.5, 1.0)
        L = min(int(1.2 * fs), n - int(t0 * fs))
        tt = np.arange(L) / fs
        tau = rng.uniform(0.12, 0.25)
        tw = np.exp(-tt / tau) * (np.sin(TWO_PI * f * tt) + 0.25 * np.sin(TWO_PI * 2.76 * f * tt))
        na = int(0.003 * fs)
        tw[:na] *= 0.5 - 0.5 * np.cos(np.pi * np.arange(na) / na)
        tw[-(L // 8):] *= 0.5 + 0.5 * np.cos(np.pi * (np.arange(L // 8) + 1) / (L // 8))
        i0 = int(t0 * fs)
        y[i0:i0 + L] += a * tw
    # faint airy swoosh (band-passed noise) swelling into the top of the arpeggio
    tt = np.arange(n) / fs
    sw = lowpass(highpass(rng.standard_normal(n), 4500.0, fs), 10000.0, fs)
    env = seg_env(tt, [(0.0, 0.0), (0.40, 1.0), (dur, 0.0)]) * np.exp(-np.clip(tt - 0.40, 0, None) / 0.5)
    y += 0.035 * sw / np.max(np.abs(sw)) * env
    # hall shimmer
    ir = make_ir(rng, fs, 1.7, 0.9, length=1.8, predelay=0.015, n_early=6,
                 early_span=(0.008, 0.04), early_frac=0.2, lp_fc=9000.0)
    y = y + 0.5 * fft_convolve(y, ir)[:n]
    y = highshelf(y, 8000.0, fs, -3.0)
    y = highpass(y, 250.0, fs)
    fade(y, fs, 0.002, 0.6)
    return y


# ----------------------------------------------------------------------------------------------
# Encoding, measuring, spectrograms
# ----------------------------------------------------------------------------------------------

def ffmpeg_decode(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "f32le", "-acodec", "pcm_f32le",
                          "pipe:1"], capture_output=True, check=True).stdout
    return np.frombuffer(raw, dtype="<f4").astype(np.float64)


def ffprobe(path):
    out = subprocess.run(["ffprobe", "-v", "error", "-show_entries",
                          "stream=codec_name,sample_rate,channels:format=duration", "-of", "json", path],
                         capture_output=True, text=True, check=True).stdout
    j = json.loads(out)
    s = j["streams"][0]
    return s["codec_name"], int(s["sample_rate"]), int(s["channels"]), float(j["format"]["duration"])


def encode_ogg(x, path, target_db):
    """48 kHz float -> soxr 44.1 kHz -> Vorbis q4 mono. Re-encodes until the decoded peak sits
    within 0.2 dB of target_db (resampling + Vorbis move peaks a little)."""
    x = normalize_peak(x, target_db)
    gain = 1.0
    for _ in range(4):
        cmd = ["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(FS), "-ac", "1", "-i", "pipe:0",
               "-af", "aresample=%d:resampler=soxr:precision=28" % FS_OUT,
               "-c:a", "libvorbis", "-q:a", "4", "-ac", "1", "-ar", str(FS_OUT),
               "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact", path]
        subprocess.run(cmd, input=(x * gain).astype("<f4").tobytes(), check=True)
        pk = dbfs(np.max(np.abs(ffmpeg_decode(path))))
        if abs(pk - target_db) <= 0.2:
            break
        gain *= 10 ** ((target_db - pk) / 20.0)
    return len(x)


def write_wav16(path, x, fs):
    q = np.clip(np.round(x * 32767.0), -32768, 32767).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(fs)
        w.writeframes(q.tobytes())


def read_wav16(path):
    with wave.open(path, "rb") as w:
        assert w.getsampwidth() == 2
        q = np.frombuffer(w.readframes(w.getnframes()), dtype="<i2")
        return q, w.getframerate(), w.getnchannels()


def measure(path, expected_n=None):
    codec, sr, ch, dur = ffprobe(path)
    y = ffmpeg_decode(path)
    if path.endswith(".wav"):
        q, _, _ = read_wav16(path)
        clipped = int(np.sum((q >= 32767) | (q <= -32768)))
    else:
        clipped = int(np.sum(np.abs(y) >= 0.9999))
    edge = 8   # first/last 8 samples (~0.18 ms): should be ~silent (no start/end click)
    row = dict(file=os.path.basename(path), codec=codec, sr=sr, ch=ch, dur=dur,
               dec_dur=len(y) / sr, peak=dbfs(np.max(np.abs(y))), rms=dbfs(rms(y)),
               dc=float(np.mean(y)), clipped=clipped,
               edge=dbfs(max(np.max(np.abs(y[:edge])), np.max(np.abs(y[-edge:])))))
    if expected_n is not None:
        row["len_err_ms"] = 1000.0 * (len(y) - expected_n) / sr
    return row, y


def colormap(v):
    """v in [0,1] -> RGB uint8 (black -> violet -> magenta -> orange -> pale yellow)."""
    stops = np.array([[0, 0, 0], [40, 10, 90], [150, 30, 120], [240, 100, 40], [255, 245, 170]], float)
    pos = np.linspace(0.0, 1.0, len(stops))
    return np.stack([np.interp(v, pos, stops[:, c]) for c in range(3)], axis=-1).astype(np.uint8)


def write_png(path, rgb):
    h, w, _ = rgb.shape
    raw = b"".join(b"\x00" + rgb[r].tobytes() for r in range(h))

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    with open(path, "wb") as fh:
        fh.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                 + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def spectrogram_png(path, y, sr, win, fmax, fgrid, tgrid, width=900, height=320, dyn=80.0):
    """Top strip: waveform peak envelope (dim lines at +-0.5 = -6 dBFS). Below: STFT magnitude,
    0..fmax linear, dyn dB range; grid lines every fgrid Hz and every tgrid s."""
    hop = max(8, int(math.ceil((len(y) - win) / float(width))))
    pad = np.concatenate([y, np.zeros(win)])
    frames = np.lib.stride_tricks.sliding_window_view(pad, win)[::hop][:width]
    S = np.abs(np.fft.rfft(frames * np.hanning(win), axis=1))
    S = 20.0 * np.log10(S + 1e-9)
    S -= S.max()
    freqs = np.fft.rfftfreq(win, 1.0 / sr)
    rowf = np.linspace(fmax, 0.0, height)
    img = np.stack([np.interp(rowf, freqs, col) for col in S], axis=1)   # height x frames
    rgb = colormap(np.clip((img + dyn) / dyn, 0.0, 1.0))
    ncol = rgb.shape[1]
    for fg in np.arange(fgrid, fmax, fgrid):
        r = int(round((1.0 - fg / fmax) * (height - 1)))
        rgb[r] = (0.6 * rgb[r] + 0.4 * 160).astype(np.uint8)
    times = (np.arange(ncol) * hop + win / 2.0) / sr
    for tg in np.arange(tgrid, times[-1], tgrid):
        c = int(np.argmin(np.abs(times - tg)))
        rgb[:, c] = (0.6 * rgb[:, c] + 0.4 * 160).astype(np.uint8)
    eh = 60
    env = np.zeros((eh, ncol, 3), np.uint8)
    env[:] = (18, 18, 26)
    for c in range(ncol):
        seg = y[c * hop: c * hop + hop]
        pk = float(np.max(np.abs(seg))) if len(seg) else 0.0
        hgt = int(round(pk * (eh / 2 - 1)))
        env[eh // 2 - hgt: eh // 2 + hgt + 1, c] = (190, 215, 255)
    for r in (eh // 2 - int(0.5 * (eh / 2 - 1)), eh // 2 + int(0.5 * (eh / 2 - 1))):
        env[r] = np.maximum(env[r], 70)
    sep = np.full((3, ncol, 3), 255, np.uint8)
    write_png(path, np.concatenate([env, sep, rgb], axis=0))


SPEC_STYLE = {  # kind -> (window, fmax, freq grid, time grid)
    "sleigh": (1024, 22050.0, 2000.0, 1.0),
    "hohoho": (2048, 5000.0, 1000.0, 0.5),
    "snowstep": (256, 22050.0, 2000.0, 0.05),
    "unlock": (1024, 22050.0, 2000.0, 0.5),
}


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--no-spectrograms", action="store_true")
    args = ap.parse_args()
    os.makedirs(OUT_DIR, exist_ok=True)
    expected = {}   # file -> expected decoded sample count at 44.1 kHz

    for p in SLEIGHS:
        path = os.path.join(OUT_DIR, p["name"] + ".ogg")
        n48 = encode_ogg(make_sleigh(p), path, -3.0)
        expected[path] = int(round(n48 * FS_OUT / FS))
        print("wrote", path, flush=True)
    for p in HOHOHO:
        path = os.path.join(OUT_DIR, p["name"] + ".ogg")
        n48 = encode_ogg(make_hohoho(p), path, -3.0)
        expected[path] = int(round(n48 * FS_OUT / FS))
        print("wrote", path, flush=True)
    for i, p in enumerate(STEPS):
        path = os.path.join(OUT_DIR, "snowstep%d.wav" % (i + 1))
        x = make_snowstep(p, 6001 + i)
        write_wav16(path, x, FS_STEP)
        expected[path] = len(x)
        print("wrote", path, flush=True)
    path = os.path.join(OUT_DIR, "unlock.ogg")
    n48 = encode_ogg(make_unlock(), path, -2.0)
    expected[path] = int(round(n48 * FS_OUT / FS))
    print("wrote", path, flush=True)

    # --- verify every file from its decoded bytes ---
    print()
    print("| file | codec | rate | ch | duration s | decoded len err ms | peak dBFS | RMS dBFS | DC offset | clipped samples | edge peak dBFS |")
    print("|---|---|---|---|---|---|---|---|---|---|---|")
    decoded, failures = {}, []
    for path, n_exp in expected.items():
        row, y = measure(path, n_exp)
        decoded[path] = (y, row["sr"])
        print("| %s | %s | %d | %d | %.3f | %+.2f | %.2f | %.2f | %+.6f | %d | %.1f |" % (
            row["file"], row["codec"], row["sr"], row["ch"], row["dur"], row["len_err_ms"], row["peak"],
            row["rms"], row["dc"], row["clipped"], row["edge"]))
        if row["clipped"] or row["sr"] != FS_OUT or row["ch"] != 1 or abs(row["len_err_ms"]) > 5.0 \
                or row["peak"] > -1.0 or abs(row["dc"]) > 1e-3 or row["edge"] > -40.0:
            failures.append(row["file"])
    if failures:
        print("CHECK FAILED:", ", ".join(failures))

    if not args.no_spectrograms:
        os.makedirs(SPEC_DIR, exist_ok=True)
        for path, (y, sr) in decoded.items():
            base = os.path.splitext(os.path.basename(path))[0]
            if base.startswith("snowstep"):
                continue
            kind = base.rstrip("0123456789")
            win, fmax, fg, tg = SPEC_STYLE[kind]
            spectrogram_png(os.path.join(SPEC_DIR, base + ".png"), y, sr, win, fmax, fg, tg)
        steps = [decoded[p] for p in expected if os.path.basename(p).startswith("snowstep")]
        gap = np.zeros(int(0.05 * FS_STEP))
        sheet = np.concatenate([np.concatenate([y, gap]) for y, _ in steps])
        win, fmax, fg, tg = SPEC_STYLE["snowstep"]
        spectrogram_png(os.path.join(SPEC_DIR, "snowsteps_all.png"), sheet, FS_STEP, win, fmax, fg, 0.1,
                        width=1100)
        print("spectrograms in", SPEC_DIR)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
