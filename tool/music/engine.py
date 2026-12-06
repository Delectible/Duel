"""Duel's music engine: tracks written as notes, played on real sampled
instruments (CC0 SoundFonts via fluidsynth) and a few synths made here,
mixed, looped seamlessly and saved as mp3.

Nothing here is a loop or sample pack: every note comes from tracks.py.
See README.md for the instruments it needs and how to run it.
"""

from __future__ import annotations

import math
import os
import re
import subprocess
import tempfile
import zlib
from dataclasses import dataclass, field

import mido
import numpy as np
import pyloudnorm
import scipy.signal as sig
from scipy.io import wavfile
from scipy.ndimage import minimum_filter1d, uniform_filter1d
from pedalboard import (
    Bitcrush,
    Chorus,
    Compressor,
    Distortion,
    HighpassFilter,
    HighShelfFilter,
    LowpassFilter,
    LowShelfFilter,
    Pedalboard,
    PeakFilter,
)

SR = 44100
SF_DIR = os.path.expanduser(os.environ.get('DUEL_SF_DIR', '~/.cache/duel-music'))
FLUID_GM = '/usr/share/sounds/sf2/FluidR3_GM.sf2'

# Sampled instruments: (soundfont, bank, program).
SALAMANDER = ('SalamanderGrandPiano-V3+20200602.sf2', 0, 0)
UPRIGHT = ('UprightPianoKW-20220221.sf2', 0, 0)
NYLON = ('SpanishClassicalGuitar-20190618.sf2', 0, 0)
SAX = ('TenorSaxophone-20200717.sf2', 0, 0)
GM_BASS = ('gm', 0, 32)
GM_FRETLESS = ('gm', 0, 35)
GM_VIBES = ('gm', 0, 11)
GM_CELESTA = ('gm', 0, 8)
GM_MUSICBOX = ('gm', 0, 10)
GM_KALIMBA = ('gm', 0, 108)
GM_MARIMBA = ('gm', 0, 12)
GM_STRINGS = ('gm', 0, 49)
GM_BRUSH = ('gm', 128, 40)
GM_JAZZKIT = ('gm', 128, 32)


def sf_path(name: str) -> str:
    if name == 'gm':
        return FLUID_GM
    for root, _, files in os.walk(SF_DIR, followlinks=True):
        if name in files:
            return os.path.join(root, name)
    raise SystemExit(f'Missing {name}: see tool/music/README.md')


# ---------------------------------------------------------------- notes

_PC = {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11}


def pitch(name: str) -> int:
    """'Bb3' -> 58 (C4 = 60)."""
    m = re.fullmatch(r'([A-G])([#b]*)(-?\d)', name)
    if not m:
        raise ValueError(name)
    pc = _PC[m[1]] + m[2].count('#') - m[2].count('b')
    return 12 * (int(m[3]) + 1) + pc


def pc_of(name: str) -> int:
    m = re.fullmatch(r'([A-G])([#b]*)', name)
    return (_PC[m[1]] + m[2].count('#') - m[2].count('b')) % 12


@dataclass
class Note:
    t: float  # beats from the start
    dur: float  # beats
    p: int  # midi pitch
    v: int = 80  # velocity


@dataclass
class Part:
    name: str
    inst: object  # sf2 tuple, or a synth name: 'ep', 'pad', 'sub', 'drums', 'pluck'
    notes: list = field(default_factory=list)
    pedal: list = field(default_factory=list)  # (on beat, off beat): sustain pedal
    level: float = 0.0  # dB, relative to the other parts
    pan: float = 0.0  # -1 left .. 1 right
    width: float = 1.0
    rev: float = 0.2  # send to the hall
    room: float = 0.0  # send to the small room
    fx: list = field(default_factory=list)  # pedalboard plugins
    swing: float | None = None  # None: the track's
    jitter: float = 0.006  # seconds
    vjitter: float = 6
    duck: float = 0.0  # ducked by the kick (0..1)
    vibrato: bool = False  # sax: delayed vibrato + swells
    opts: dict = field(default_factory=dict)

    def add(self, t, dur, p, v=80):
        self.notes.append(Note(t, dur, p if isinstance(p, int) else pitch(p), int(v)))
        return self


def melody(text: str, start: float = 0, v: int = 84, transpose: int = 0) -> list:
    """'Bb4:1.5 r:.5 G4:1 F4>:2' -> notes. '>' accents, '<' softens,
    'x2' after a group in [] repeats it."""
    notes, t = [], start
    for tok in _expand(text.split()):
        name, dur = tok.split(':')
        d = float(dur)
        vel = v
        if name.endswith('>'):
            vel, name = v + 14, name[:-1]
        elif name.endswith('<'):
            vel, name = v - 16, name[:-1]
        if name != 'r':
            notes.append(Note(t, d, pitch(name) + transpose, vel))
        t += d
    return notes


def _expand(toks):
    out, stack = [], [[]]
    for tok in toks:
        if tok == '[':
            stack.append([])
        elif tok.startswith(']'):
            grp = stack.pop()
            n = int(tok[2:]) if tok.startswith(']x') else 1
            stack[-1].extend(grp * n)
        else:
            stack[-1].append(tok)
    out = stack[0]
    return out


def beats_of(text: str) -> float:
    return sum(float(t.split(':')[1]) for t in _expand(text.split()))


# ---------------------------------------------------------------- chords

QUAL = {
    '': [0, 4, 7],
    'm': [0, 3, 7],
    'maj7': [0, 4, 7, 11],
    'maj9': [0, 4, 7, 11, 14],
    'maj7#11': [0, 4, 7, 11, 18],
    'maj13': [0, 4, 7, 11, 14, 21],
    '6': [0, 4, 7, 9],
    '69': [0, 4, 7, 9, 14],
    'add9': [0, 4, 7, 14],
    'm7': [0, 3, 7, 10],
    'm9': [0, 3, 7, 10, 14],
    'm11': [0, 3, 7, 10, 14, 17],
    'm6': [0, 3, 7, 9],
    'm69': [0, 3, 7, 9, 14],
    'mmaj9': [0, 3, 7, 11, 14],
    'm7b5': [0, 3, 6, 10],
    'dim7': [0, 3, 6, 9],
    '7': [0, 4, 7, 10],
    '9': [0, 4, 7, 10, 14],
    '13': [0, 4, 7, 10, 14, 21],
    '7b9': [0, 4, 7, 10, 13],
    '7#9': [0, 4, 7, 10, 15],
    '7alt': [0, 4, 8, 10, 13, 15],
    '7b13': [0, 4, 7, 10, 14, 20],
    '13b9': [0, 4, 7, 10, 13, 21],
    '7sus': [0, 5, 7, 10],
    '9sus': [0, 5, 7, 10, 14],
    '13sus': [0, 5, 7, 10, 14, 21],
}

# What a pianist's left hand plays (no root; the bass has it).
ROOTLESS = {
    '': [0, 4, 7],
    'm': [0, 3, 7],
    'maj7': [4, 7, 11, 14],
    'maj9': [4, 7, 11, 14],
    'maj7#11': [4, 6, 11, 14],
    'maj13': [4, 9, 11, 14],
    '6': [4, 7, 9, 14],
    '69': [4, 7, 9, 14],
    'add9': [4, 7, 12, 14],
    'm7': [3, 7, 10, 14],
    'm9': [3, 7, 10, 14],
    'm11': [3, 5, 10, 14],
    'm6': [3, 7, 9, 14],
    'm69': [3, 7, 9, 14],
    'mmaj9': [3, 7, 11, 14],
    'm7b5': [0, 3, 6, 10],
    'dim7': [0, 3, 6, 9],
    '7': [4, 7, 10, 14],
    '9': [4, 7, 10, 14],
    '13': [4, 9, 10, 14],
    '7b9': [4, 7, 10, 13],
    '7#9': [4, 10, 15, 19],
    '7alt': [4, 8, 10, 13],
    '7b13': [4, 8, 10, 14],
    '13b9': [4, 9, 10, 13],
    '7sus': [5, 7, 10, 14],
    '9sus': [5, 7, 10, 14],
    '13sus': [5, 9, 10, 14],
}


@dataclass
class Chord:
    root: int  # pitch class
    qual: str
    bass: int  # pitch class

    @property
    def tones(self):
        return [(self.root + i) % 12 for i in QUAL[self.qual]]

    @property
    def rootless(self):
        return [(self.root + i) % 12 for i in ROOTLESS[self.qual]]

    def scale(self):
        """Notes a melody can sit on over this chord (chord + tensions)."""
        q = self.qual
        if q.startswith('maj') or q in ('', '6', '69', 'add9'):
            s = [0, 2, 4, 7, 9, 11] + ([6] if '#11' in q else [])
        elif q == 'm7b5':
            s = [0, 3, 5, 6, 8, 10]
        elif q == 'dim7':
            s = [0, 2, 3, 5, 6, 8, 9, 11]
        elif q.startswith('m'):
            s = [0, 2, 3, 5, 7, 9, 10] + ([11] if 'maj' in q else [])
        elif 'sus' in q:
            s = [0, 2, 5, 7, 9, 10]
        elif 'alt' in q:
            s = [0, 1, 3, 4, 6, 8, 10]
        elif 'b9' in q or 'b13' in q or '#9' in q:
            s = [0, 1, 3, 4, 7, 8, 9, 10]
        else:
            s = [0, 2, 4, 7, 9, 10]
        return {(self.root + i) % 12 for i in s}


def chord(sym: str) -> Chord:
    m = re.fullmatch(r'([A-G][#b]?)([^/]*)(?:/([A-G][#b]?))?', sym)
    if not m or m[2] not in QUAL:
        raise ValueError(sym)
    r = pc_of(m[1])
    return Chord(r, m[2], pc_of(m[3]) if m[3] else r)


def prog(text: str) -> list:
    """'Abmaj9 | Gm7 | Fm9 Bb13 |' -> [(beat, beats, Chord)], 4/4 unless meter given."""
    return prog_in(text, 4)


def prog_in(text: str, per_bar: float) -> list:
    out, t = [], 0.0
    for bar in [b.strip() for b in text.strip().strip('|').split('|')]:
        syms = bar.split()
        d = per_bar / len(syms)
        for s in syms:
            if s == '%':
                b0, d0, c0 = out[-1]
                out[-1] = (b0, d0 + d, c0)
            else:
                out.append((t, d, chord(s)))
            t += d
    return out


def at(chords, beat):
    for b, d, c in chords:
        if b <= beat < b + d:
            return c
    return chords[-1][2]


def voice(pcs, prev, lo=50, hi=74, center=62):
    """Voicing of these pitch classes nearest the previous one (close
    position inversions and drop-2s, inside lo..hi)."""
    pcs = sorted(set(pcs))
    cands = []
    for base in range(lo - 12, hi):
        if base % 12 not in pcs:
            continue
        k = pcs.index(base % 12)
        rot = pcs[k:] + pcs[:k]
        close, last = [], base - 1
        for pc in rot:
            n = last + 1
            while n % 12 != pc:
                n += 1
            close.append(n)
            last = n
        cands.append(close)
        if len(close) >= 4:
            d2 = sorted(close[:-2] + [close[-2] - 12] + close[-1:])
            cands.append(d2)
    good = []
    for c in cands:
        if c[0] < lo or c[-1] > hi:
            continue
        if any(b - a <= 2 and a < 52 for a, b in zip(c, c[1:])):
            continue  # mud: seconds down low
        good.append(c)
    if not good:
        return voice(pcs, prev, lo - 3, hi + 3, center)

    def cost(c):
        if prev:
            mv = sum(abs(a - b) for a, b in zip(sorted(c), sorted(prev)))
            mv += 3 * abs(len(c) - len(prev))
        else:
            mv = 0
        return mv + 0.6 * abs(sum(c) / len(c) - center)

    return min(good, key=cost)


def lowest(pc, lo):
    n = lo
    while n % 12 != pc:
        n += 1
    return n


# ---------------------------------------------------------------- timing


@dataclass
class Clock:
    bpm: float
    swing: float = 0.5  # 0.5 straight; 0.6 ~ triplet-ish
    grid: float = 0.5  # what swings: 0.5 = eighths, 0.25 = sixteenths

    def sec(self, beat, swing=None):
        s = self.swing if swing is None else swing
        g = self.grid
        cell = math.floor(beat / g / 2 + 1e-9)
        f = beat - cell * 2 * g
        if f <= g:
            f2 = f / g * (2 * g * s)
        else:
            f2 = 2 * g * s + (f - g) / g * (2 * g * (1 - s))
        return (cell * 2 * g + f2) * 60 / self.bpm


# ---------------------------------------------------------------- synths


def adsr(n, a, d, s, r, gate):
    """Envelope n samples long; gate = samples before release."""
    t = np.arange(n) / SR
    g = gate / SR
    env = np.where(t < a, t / max(a, 1e-4), s + (1 - s) * np.exp(-(t - a) / max(d, 1e-4)))
    held = env[min(gate, n - 1)] if gate < n else env[-1]
    rel = held * np.exp(-(t - g) / max(r, 1e-4))
    return np.where(t < g, env, rel)


def hz(p):
    return 440 * 2 ** ((p - 69) / 12)


def ep_note(p, v, dur, rng, bright=1.0):
    """FM electric piano: a tine bark that softens to a round tone."""
    f = hz(p)
    vel = v / 127
    tail = 0.5
    n = int((dur + tail) * SR)
    t = np.arange(n) / SR
    decay = 2.8 * (2 ** (-(p - 60) / 24))
    env = np.exp(-t / decay) * np.minimum(1, t / 0.002)
    gate = int(dur * SR)
    if gate < n:
        env[gate:] *= np.exp(-(t[gate:] - dur) / 0.12)
    i1 = (0.4 + 1.6 * vel**1.5) * bright * np.exp(-t / 0.5) + 0.25 * bright
    body = np.sin(2 * np.pi * f * t + i1 * np.sin(2 * np.pi * f * t))
    det = np.sin(2 * np.pi * f * 1.003 * t + 0.6 * i1 * np.sin(2 * np.pi * f * 1.003 * t))
    i2 = 1.2 * vel**2 * bright * np.exp(-t / 0.018)
    tine = np.sin(2 * np.pi * f * t + i2 * np.sin(2 * np.pi * 14 * f * t)) * np.exp(-t / 0.05)
    y = (0.65 * body + 0.3 * det + 0.25 * vel * tine) * env
    return y * (0.3 + 0.7 * vel)


_tables = {}


def _table(nh, roll):
    key = (nh, roll)
    if key not in _tables:
        x = np.arange(4096) / 4096
        w = np.zeros(4096)
        for k in range(1, nh + 1):
            w += np.sin(2 * np.pi * k * x) / k * math.exp(-k * roll)
        _tables[key] = w / np.max(np.abs(w))
    return _tables[key]


def osc(freq, n, nh, roll, phase0=0.0, fm=None):
    tab = _table(nh, roll)
    inc = freq / SR
    if fm is not None:
        inc = inc * fm
        ph = (phase0 + np.cumsum(inc)) % 1
    else:
        ph = (phase0 + inc * np.arange(n)) % 1
    idx = ph * 4096
    i0 = idx.astype(int)
    fr = idx - i0
    return tab[i0] * (1 - fr) + tab[(i0 + 1) % 4096] * fr


def pad_note(p, v, dur, rng, warm=0.35, attack=1.2, release=1.8):
    f = hz(p)
    n = int((dur + release * 2) * SR)
    nh = max(1, min(40, int(4500 / f)))
    t = np.arange(n) / SR
    y = np.zeros(n)
    for det in (-0.07, 0.0, 0.06):
        drift = 1 + 0.0015 * np.sin(2 * np.pi * (0.13 + rng.random() * 0.1) * t + rng.random() * 6)
        y += osc(f * 2 ** (det / 12), n, nh, warm, rng.random(), fm=drift)
    env = adsr(n, attack, 1.0, 0.85, release, int(dur * SR))
    return y * env * (v / 127) / 3


def sub_note(p, v, dur, rng, pluck=0.25):
    f = hz(p)
    n = int((dur + 0.15) * SR)
    t = np.arange(n) / SR
    y = np.sin(2 * np.pi * f * t) + 0.22 * np.sin(4 * np.pi * f * t + 0.3) + 0.06 * np.sin(6 * np.pi * f * t)
    env = adsr(n, 0.006, pluck, 0.7, 0.07, int(dur * SR))
    y = np.tanh(1.6 * y * env) / np.tanh(1.6)
    return y * (v / 127)


def pluck_note(p, v, dur, rng, decay=0.996):
    """Karplus-Strong: a soft plucked string (harp-ish)."""
    f = hz(p)
    n = int((dur + 1.2) * SR)
    period = SR / f
    L = int(period)
    frac = period - L
    buf = (rng.random(L) * 2 - 1) * (v / 127)
    buf = np.convolve(buf, np.ones(4) / 4, mode='same')
    out = np.zeros(n)
    out[:L] = buf
    for i in range(L, n):
        a = out[i - L]
        b = out[i - L - 1] if i - L - 1 >= 0 else 0
        out[i] = decay * ((1 - frac) * a + frac * b) * 0.5 + decay * 0.5 * a
    return out


# drums ------------------------------------------------------------


def _noise(n, rng):
    return rng.standard_normal(n)


def _bp(x, lo, hi, order=2):
    sos = sig.butter(order, [lo, hi], btype='band', fs=SR, output='sos')
    return sig.sosfilt(sos, x)


def _hp(x, f, order=2):
    return sig.sosfilt(sig.butter(order, f, btype='high', fs=SR, output='sos'), x)


def _lp(x, f, order=2):
    return sig.sosfilt(sig.butter(order, f, btype='low', fs=SR, output='sos'), x)


def drum_hit(kind, v, rng, opts):
    vel = v / 127
    if kind == 'kick':
        n = int(0.5 * SR)
        t = np.arange(n) / SR
        base = opts.get('kick_hz', 50)
        f = base + 95 * np.exp(-t / 0.032)
        ph = 2 * np.pi * np.cumsum(f) / SR
        y = np.sin(ph) * np.exp(-t / opts.get('kick_decay', 0.26))
        click = _hp(_noise(n, rng), 2500) * np.exp(-t / 0.003) * 0.08
        y = np.tanh(1.8 * (y + click)) * vel
    elif kind == 'snare':
        n = int(0.4 * SR)
        t = np.arange(n) / SR
        body = (np.sin(2 * np.pi * 190 * t) * np.exp(-t / 0.055) + 0.5 * np.sin(2 * np.pi * 330 * t) * np.exp(-t / 0.03))
        nz = _bp(_noise(n, rng), 900, 5500) * np.exp(-t / opts.get('snare_decay', 0.15))
        y = (0.55 * body + 0.9 * nz / 3) * vel
    elif kind == 'rim':
        n = int(0.12 * SR)
        t = np.arange(n) / SR
        y = (np.sin(2 * np.pi * 1650 * t) * np.exp(-t / 0.01) + 0.6 * np.sin(2 * np.pi * 820 * t) * np.exp(-t / 0.02))
        y += _bp(_noise(n, rng), 2000, 6000) * np.exp(-t / 0.004) * 0.2
        y = _bp(y, 400, 7000) * vel
    elif kind == 'snap':
        n = int(0.2 * SR)
        t = np.arange(n) / SR
        y = _bp(_noise(n, rng), 1400, 4200) * np.exp(-t / 0.045) * 0.5
        y += _bp(_noise(n, rng), 2500, 5000) * np.exp(-t / 0.006) * 0.4
        y *= vel
    elif kind in ('hat', 'ohat'):
        n = int((0.5 if kind == 'ohat' else 0.12) * SR)
        t = np.arange(n) / SR
        metal = np.zeros(n)
        for fr in (205.3, 304.4, 369.6, 522.7, 540.0, 800.0):
            metal += np.sign(np.sin(2 * np.pi * fr * 1.7 * t + rng.random() * 6))
        y = _bp(0.4 * metal / 6 + _noise(n, rng) * 0.6, 5500, 11000, 2)
        y *= np.exp(-t / (0.22 if kind == 'ohat' else opts.get('hat_decay', 0.032)))
        y *= vel * 0.32
    elif kind == 'shaker':
        n = int(0.15 * SR)
        t = np.arange(n) / SR
        env = np.minimum(1, t / 0.012) * np.exp(-np.maximum(0, t - 0.012) / 0.045)
        y = _bp(_noise(n, rng), 3500, 9000) * env * vel * 0.4
    elif kind == 'swirl':
        L = opts.get('swirl_len', 0.8)
        n = int(L * SR)
        t = np.arange(n) / SR
        env = np.sin(np.pi * t / L) ** 1.6
        y = _bp(_noise(n, rng), 1300, 5200) * env * vel * 0.18
    elif kind in ('ride', 'bell'):
        y = _ride(kind, rng, opts) * vel ** (1.3 if kind == 'ride' else 1.0)
    elif kind == 'stick':
        # cross-stick: a woody knock, rounder than the rim shot
        n = int(0.15 * SR)
        t = np.arange(n) / SR
        y = (np.sin(2 * np.pi * 520 * t) * np.exp(-t / 0.018) + 0.7 * np.sin(2 * np.pi * 1180 * t) * np.exp(-t / 0.012))
        y += _bp(_noise(n, rng), 1200, 4500) * np.exp(-t / 0.006) * 0.35
        y = _bp(y, 250, 6000) * vel * 0.8
    elif kind == 'bsweep':
        y = _brush_sweep(opts.get('_dur', 0.8), v, rng, opts)
    elif kind in ('btap', 'bslap'):
        y = _brush_tap(kind == 'bslap', v, rng, opts)
    elif kind == 'rride':
        y = _rec_ride(v, rng)
    elif kind == 'fhat':
        y = _foot_hat(v, rng)
    elif kind == 'tom':
        n = int(0.5 * SR)
        t = np.arange(n) / SR
        f = opts.get('tom_hz', 140) * (1 + 0.3 * np.exp(-t / 0.03))
        y = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / 0.18) * vel
    elif kind == 'conga':
        n = int(0.35 * SR)
        t = np.arange(n) / SR
        f = opts.get('conga_hz', 330) * (1 + 0.15 * np.exp(-t / 0.01))
        y = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / 0.11)
        y += _bp(_noise(n, rng), 1500, 5000) * np.exp(-t / 0.004) * 0.25
        y *= vel
    else:
        raise ValueError(kind)
    return y


# Brushes are real recordings: Karoryfer's Swirly Drums (CC0), see README.
BRUSHES = os.environ.get('DUEL_BRUSHES', os.path.expanduser('~/.cache/duel-music/swirly-drums'))
_WAVS = {}


def _wav(rel):
    """One Swirly Drums sample as floats at SR (they're 44.1 kHz mono)."""
    if rel not in _WAVS:
        import wave
        path = os.path.join(BRUSHES, 'Samples', rel)
        if not os.path.exists(path):
            raise FileNotFoundError(f'{path}: brush samples missing, see tool/music/README.md')
        with wave.open(path) as w:
            _WAVS[rel] = np.frombuffer(w.readframes(w.getnframes()), np.int16) / 32768.0
    return _WAVS[rel]


def _brush_sweep(L, v, rng, opts):
    """One stroke of the brush round the head: a slice of a recorded stir
    (both mics of the same take), swelling in and lifting off."""
    L = max(0.2, L)
    layer = opts.get('stir', 1 if v < 66 else 2)
    rr = int(rng.integers(1, 5))
    wires = _wav(f'snare_stir/stir_dl{layer}_rr{rr}.wav')
    skin = _wav(f'snare_stir/stir_dl{layer}_skin_rr{rr}.wav')
    n = int((L + 0.12) * SR)
    o = int(rng.integers(0, len(wires) - n))
    x = skin[o:o + n] * 1.2 if opts.get('skin_only') else wires[o:o + n] * 0.7 + skin[o:o + n] * 0.6
    t = np.arange(n) / SR
    if opts.get('pulse'):
        # each stroke leans in on the beat and fades out before the next,
        # so the sweeps breathe instead of scraping on and on
        u = np.clip(t / (L + 0.12), 0, 1)
        rise = u ** 0.35 * (1 - u) ** 1.6 / (0.18 ** 0.35 * 0.82 ** 1.6)
    else:
        rise = np.clip(t / (0.35 * L), 0, 1) ** 1.5
    fall = np.clip((L + 0.12 - t) / 0.18, 0, 1)
    gain = {1: 9.0, 2: 5.5, 3: 4.0, 4: 6.0}[layer]
    return x * rise * fall * gain * (v / 72) * opts.get('sweep_gain', 1.0)


def _brush_tap(slap, v, rng, opts):
    """A recorded brush hit, top and bottom mics; the velocity picks the layer."""
    vl = int(np.clip(round(1 + (v / 127) ** 1.1 * 11 + (2 if slap else 0)), 1, 12))
    rr = int(rng.integers(1, 5))
    top = _wav(f'snare_main/snare_hit_vl{vl}_rr{rr}_top.wav')
    btm = _wav(f'snare_main/snare_hit_vl{vl}_rr{rr}_btm.wav')
    m = min(len(top), len(btm))
    return (top[:m] + 0.6 * btm[:m]) * 2.2 * opts.get('tap_gain', 1.0)


def _rec_ride(v, rng):
    """A recorded ride cymbal, cut to 3 s; soft velocities keep to the gentle layers."""
    vl = int(np.clip(round(1 + (v / 127) * 14), 1, 15))
    x = _wav(f'ride/ride_vl{vl}_rr{int(rng.integers(1, 5))}.wav')[:3 * SR]
    return x * np.minimum(1, (len(x) - np.arange(len(x))) / (0.5 * SR)) * 1.4


def _foot_hat(v, rng):
    """The hi-hat closed with the foot, recorded with the brushes."""
    vl = int(np.clip(round(1 + (v / 127) * 8), 1, 9))
    return _wav(f'hat_foot/hh_foot_vl{vl}_rr{int(rng.integers(1, 5))}.wav') * 1.6


_RIDES = {}


def _ride(kind, rng, opts):
    """A ride cymbal: a stick tick on top of many inharmonic partials, high
    ones dying first, so it rings dark. A few takes are made once and picked
    at random (each slightly different), as a drummer never hits it the same."""
    key = (kind, opts.get('ride_dark', 1.0))
    if key not in _RIDES:
        r = np.random.default_rng(zlib.crc32(repr(key).encode()))
        L = 2.6 if kind == 'ride' else 1.6
        n = int(L * SR)
        t = np.arange(n) / SR
        takes = []
        for _ in range(4):
            y = np.zeros(n)
            # the wash: partials spread log-wise, a bump around 3.5-5 kHz
            fs = np.exp(r.uniform(np.log(420), np.log(11000), 70))
            for f in fs:
                a = np.exp(-((np.log(f / 4200)) ** 2) / 1.1) * r.uniform(0.4, 1.0)
                tau = 1.9 * (1000 / f) ** 0.55 * key[1]
                ph = r.random() * 6.28
                # a slow beat between near partials gives the shimmer
                y += a * np.sin(2 * np.pi * f * t + ph + 0.6 * np.sin(2 * np.pi * r.uniform(0.5, 3) * t)) * np.exp(-t / tau)
            y /= np.max(np.abs(y)) + 1e-9
            if kind == 'bell':
                ping = sum(np.sin(2 * np.pi * f * t) * np.exp(-t / 0.5) for f in (2350, 3480, 5120))
                y = 0.5 * y + 0.5 * ping / 3
            # the stick: a short click and the ping of the bow
            tick = _bp(_noise(n, r), 2500, 9000) * np.exp(-t / 0.0025)
            ping = np.sin(2 * np.pi * 3100 * t) * np.exp(-t / 0.09) * 0.25
            y = 0.55 * y * (1 - np.exp(-t / 0.002)) + 0.45 * tick + ping
            y = _bp(y, 300, 10000) * 0.18
            takes.append(y)
        _RIDES[key] = takes
    return _RIDES[key][int(rng.integers(0, 4))]


DRUM_KEYS = {
    36: 'kick',
    38: 'snare',
    37: 'rim',
    39: 'snap',
    42: 'hat',
    46: 'ohat',
    70: 'shaker',
    45: 'tom',
    63: 'conga',
    41: 'swirl',
    51: 'ride',
    53: 'bell',
    35: 'stick',
    43: 'bsweep',
    44: 'btap',
    47: 'bslap',
    48: 'fhat',
    52: 'rride',
}
KICK, SNARE, RIM, SNAP, HAT, OHAT, SHAKER, TOM, CONGA, SWIRL = 36, 38, 37, 39, 42, 46, 70, 45, 63, 41
SRIDE, SBELL, STICK = 51, 53, 35  # our own ride, its bell, a cross-stick
BSWEEP, BTAP, BSLAP, FHAT, RRIDE = 43, 44, 47, 48, 52  # recorded (Swirly Drums): brush stroke, tap, slap; foot hat; ride
# GM brush kit
BRUSH_TAP, BRUSH_SLAP, BRUSH_SWIRL, RIDE, RIDE_BELL, PEDAL_HAT, JAZZ_KICK, SIDESTICK = 38, 39, 40, 51, 53, 44, 36, 37


# ---------------------------------------------------------------- render


def _place(buf, start, y):
    if start < 0:
        y = y[-start:]
        start = 0
    end = min(len(buf), start + len(y))
    if end > start:
        buf[start:end] += y[: end - start]


def times(part, clock, rng):
    sw = part.swing
    out = []
    for nt in part.notes:
        t0 = clock.sec(nt.t, sw) + rng.normal(0, part.jitter)
        t1 = clock.sec(nt.t + nt.dur, sw)
        v = int(np.clip(nt.v + rng.normal(0, part.vjitter), 1, 127))
        out.append((max(0.0, t0), max(0.03, t1 - t0), nt.p, v))
    return out


def render_synth(part, clock, total, rng):
    buf = np.zeros(int(total * SR))
    o = part.opts
    for t0, d, p, v in times(part, clock, rng):
        if part.inst == 'ep':
            y = ep_note(p, v, d, rng, o.get('bright', 1.0))
        elif part.inst == 'pad':
            y = pad_note(p, v, d, rng, o.get('warm', 0.35), o.get('attack', 1.2), o.get('release', 1.8))
        elif part.inst == 'sub':
            y = sub_note(p, v, d, rng, o.get('pluck', 0.25))
        elif part.inst == 'pluck':
            y = pluck_note(p, v, d, rng, o.get('decay', 0.996))
        elif part.inst == 'drums':
            y = drum_hit(DRUM_KEYS[p], v, rng, {**o, '_dur': d} if p == 43 else o)
        else:
            raise ValueError(part.inst)
        _place(buf, int(t0 * SR), y)
    return np.stack([buf, buf])


def render_sf2(part, clock, total, rng, workdir):
    sf, bank, prog_ = part.inst
    ch = 9 if bank == 128 else 0
    evs = []
    for t0, d, p, v in times(part, clock, rng):
        evs.append((t0, 1, mido.Message('note_on', channel=ch, note=p, velocity=v)))
        evs.append((t0 + d, 0, mido.Message('note_off', channel=ch, note=p, velocity=0)))
        if part.vibrato:
            evs.extend(_expression(ch, t0, d, v))
    for on, off in part.pedal:
        evs.append((clock.sec(on) + 0.02, 2, mido.Message('control_change', channel=ch, control=64, value=127)))
        evs.append((clock.sec(off) - 0.01, 0, mido.Message('control_change', channel=ch, control=64, value=0)))
    evs.append((total - 0.05, 0, mido.Message('control_change', channel=ch, control=121, value=0)))
    evs.sort(key=lambda e: (e[0], e[1]))
    mf = mido.MidiFile(ticks_per_beat=1000)
    tr = mido.MidiTrack()
    mf.tracks.append(tr)
    tr.append(mido.MetaMessage('set_tempo', tempo=1_000_000))
    if bank != 128:
        tr.append(mido.Message('control_change', channel=ch, control=0, value=bank))
    tr.append(mido.Message('program_change', channel=ch, program=prog_))
    tr.append(mido.Message('control_change', channel=ch, control=7, value=110))
    tr.append(mido.Message('control_change', channel=ch, control=10, value=64))
    last = 0
    for t, _, m in evs:
        tick = int(round(t * 1000))
        m.time = max(0, tick - last)
        last = max(last, tick)
        tr.append(m)
    mid = os.path.join(workdir, f'{part.name}.mid')
    wav = os.path.join(workdir, f'{part.name}.wav')
    mf.save(mid)
    subprocess.run(
        ['fluidsynth', '-ni', '-q', '-R', '0', '-C', '0', '-g', '0.6', '-r', str(SR), '-O', 'float', '-T', 'wav',
         '-o', 'synth.polyphony=512', '-F', wav, sf_path(sf), mid],
        check=True, capture_output=True)
    y = read_wav(wav)
    out = np.zeros((2, int(total * SR)))
    n = min(out.shape[1], y.shape[1])
    out[:, :n] = y[:, :n]
    return out


def _expression(ch, t0, d, v):
    """Sax: a swell into each note and a vibrato that blooms on long ones."""
    out = []
    steps = max(2, int(d / 0.03))
    base = 70 + v * 0.3
    for i in range(steps):
        tt = t0 + i * d / steps
        x = i / steps
        e = base * (0.82 + 0.18 * min(1, x * 4)) * (1 - 0.25 * max(0, x - 0.75) * 4)
        out.append((tt, 1, mido.Message('control_change', channel=ch, control=11, value=int(np.clip(e, 0, 127)))))
        dt = tt - t0
        if dt > 0.28:
            depth = min(1, (dt - 0.28) / 0.4) * 300
            bend = int(depth * math.sin(2 * math.pi * 5.2 * dt))
            out.append((tt, 1, mido.Message('pitchwheel', channel=ch, pitch=bend)))
    out.append((t0 + d, 0, mido.Message('pitchwheel', channel=ch, pitch=0)))
    return out


# ---------------------------------------------------------------- mixing


def loudness(x):
    meter = pyloudnorm.Meter(SR)
    try:
        return meter.integrated_loudness(x.T)
    except ValueError:
        return -70.0


def panned(x, pan, width):
    mid = (x[0] + x[1]) / 2
    side = (x[0] - x[1]) / 2 * width
    l, r = mid + side, mid - side
    a = (pan + 1) * math.pi / 4
    return np.stack([l * math.cos(a) * math.sqrt(2), r * math.sin(a) * math.sqrt(2)])


def hall_ir(seconds=2.6, predelay=0.025, bright=1.0, seed=7):
    rng = np.random.default_rng(seed)
    n = int(seconds * SR)
    t = np.arange(n) / SR
    out = np.zeros((2, n + int(predelay * SR)))
    bands = [(60, 250, 1.0), (250, 1000, 0.9), (1000, 3000, 0.7), (3000, 7000, 0.5 * bright), (7000, 14000, 0.3 * bright)]
    for c in range(2):
        acc = np.zeros(n)
        for lo, hi, k in bands:
            rt = seconds * k
            acc += _bp(rng.standard_normal(n), lo, hi) * np.exp(-6.9 * t / rt)
        acc *= np.minimum(1, t / 0.01)
        out[c, int(predelay * SR):] = acc
    # a few early reflections
    for d, g in ((0.011, 0.5), (0.019, 0.35), (0.027, 0.3), (0.041, 0.2)):
        out[0, int(d * SR)] += g
        out[1, int((d + 0.003) * SR)] += g
    return out / np.sqrt(np.sum(out**2) / 2)


def room_ir():
    return hall_ir(0.7, 0.008, 0.8, seed=3)


def convolve(x, ir):
    return np.stack([sig.fftconvolve(x[c], ir[c])[: x.shape[1]] for c in range(2)])


def duck_curve(kick_secs, n, depth, release=0.18):
    g = np.ones(n)
    tl = int(release * 5 * SR)
    shape = 1 - depth * np.exp(-np.arange(tl) / (release * SR)) * np.minimum(1, np.arange(tl) / (0.004 * SR))
    for s in kick_secs:
        i = int(s * SR)
        j = min(n, i + tl)
        if i < n:
            g[i:j] = np.minimum(g[i:j], shape[: j - i])
    return g


def wow(x, depth=0.0018, rate=0.45, flutter=0.00012, frate=6.3):
    """Tape wobble, periodic over the buffer so the loop stays seamless."""
    n = x.shape[1]
    L = n / SR
    r1 = max(1, round(rate * L)) / L
    r2 = max(1, round(frate * L)) / L
    t = np.arange(n) / SR
    d = depth * (1 + np.sin(2 * np.pi * r1 * t)) / 2 + flutter * (1 + np.sin(2 * np.pi * r2 * t)) / 2
    src = (t - d) * SR
    src = np.mod(src, n)
    return np.stack([np.interp(src, np.arange(n), x[c], period=n) for c in range(2)])


def vinyl(n, rng, density=4.0, level=1.0):
    y = np.zeros(n)
    k = rng.poisson(density * n / SR)
    pos = rng.integers(0, n, k)
    amp = rng.pareto(3.0, k) * 0.15
    y[pos] = amp * rng.choice([-1, 1], k)
    y = _bp(y, 800, 9000)
    hiss = _bp(rng.standard_normal(n), 1500, 7000) * 0.006
    rumble = _lp(rng.standard_normal(n), 60) * 0.03
    m = (y + hiss + rumble) * level
    return np.stack([m, np.roll(m, 31)])


def rain(n, rng, level=1.0):
    bed = _bp(rng.standard_normal(n), 400, 9000)
    bed = _lp(bed, 5000) * (0.6 + 0.4 * _lp(rng.standard_normal(n), 0.3) * 3)
    drops = np.zeros(n)
    k = int(30 * n / SR)
    pos = rng.integers(0, n - 2000, k)
    for p in pos:
        f = rng.uniform(2000, 6000)
        L = int(SR * 0.01)
        t = np.arange(L) / SR
        drops[p:p + L] += np.sin(2 * np.pi * f * t) * np.exp(-t / 0.002) * rng.uniform(0.05, 0.3)
    out = np.stack([bed * 0.25 + drops, np.roll(bed, 1777) * 0.25 + np.roll(drops, 9001)])
    return out * level


def bubbles(n, rng, level=1.0):
    y = np.zeros(n)
    k = int(1.2 * n / SR)
    for p in rng.integers(0, n - SR, k):
        L = int(SR * rng.uniform(0.03, 0.09))
        t = np.arange(L) / SR
        f0 = rng.uniform(500, 1400)
        f = f0 * (1 + 2.5 * t / t[-1])
        y[p:p + L] += np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / (L / SR / 3)) * rng.uniform(0.1, 0.4)
    return np.stack([y, np.roll(y, 4000)]) * level


@dataclass
class Track:
    name: str
    title: str
    blurb: str
    clock: Clock
    beats: float  # loop length in beats
    parts: list
    master: list = field(default_factory=list)
    texture: object = None  # fn(n, rng) -> stereo
    texture_db: float = -30
    hall: float = 2.6
    hall_bright: float = 1.0
    wow: float = 0.0
    lofi: float = 0.0  # 0 clean .. 1 dusty
    seed: int = 1
    meter: int = 4


TAIL = 6.0


def render(track: Track, workdir: str, target_lufs=-20.0, log=print):
    rng = np.random.default_rng(track.seed)
    L = track.clock.sec(track.beats, 0.5)
    total = L + TAIL
    n = int(total * SR)
    hall = hall_ir(track.hall, bright=track.hall_bright)
    room = room_ir()
    stems = []
    kick_secs = []
    for part in track.parts:
        if part.inst == 'drums':
            sw = part.swing
            kick_secs += [track.clock.sec(nt.t, sw) for nt in part.notes if nt.p == KICK]
    for part in track.parts:
        if not part.notes:
            continue
        if part.swing is None:
            part.swing = track.clock.swing
        prng = np.random.default_rng(zlib.crc32(f'{track.seed}{part.name}'.encode()))
        if isinstance(part.inst, tuple):
            x = render_sf2(part, track.clock, total, prng, workdir)
        else:
            x = render_synth(part, track.clock, total, prng)
        if part.opts.get('trem'):
            rate, depth = part.opts['trem']
            rate = max(1, round(rate * L)) / L
            lfo = np.sin(2 * np.pi * rate * np.arange(n) / SR)
            x = x * np.stack([1 - depth * (1 + lfo) / 2, 1 - depth * (1 - lfo) / 2])
        if part.fx:
            x = Pedalboard(part.fx)(x.astype(np.float32), SR).astype(np.float64)
        x = panned(x, part.pan, part.width)
        lu = loudness(x[:, : int(L * SR)])
        if lu < -69:
            continue
        x *= 10 ** ((-20 - lu + part.level) / 20)
        if part.duck:
            x *= duck_curve(kick_secs, n, part.duck)
        stems.append((part, x))
        if os.environ.get('DUEL_STEMS'):
            write_wav(os.path.join(os.environ['DUEL_STEMS'], f'{track.name}_{part.name}.wav'), x[:, : int(L * SR)])
        log(f'  {part.name:<10} {lu:6.1f} LUFS raw')
    mix = np.zeros((2, n))
    hall_send = np.zeros((2, n))
    room_send = np.zeros((2, n))
    for part, x in stems:
        mix += x
        hall_send += x * part.rev
        room_send += x * part.room
    mix += convolve(hall_send, hall) * 0.5
    if np.any(room_send):
        mix += convolve(room_send, room) * 0.5
    if track.texture:
        tx = track.texture(n, rng)
        lt = loudness(tx[:, : int(L * SR)])
        if lt > -69:
            tx *= 10 ** ((-20 + track.texture_db - lt) / 20)
            mix += tx
    # loop: the tail rings over the start
    Ls = int(L * SR)
    loop = mix[:, :Ls].copy()
    tail = mix[:, Ls:]
    k = min(tail.shape[1], Ls)
    loop[:, :k] += tail[:, :k]
    # master over two passes so effects with memory are settled at the seam
    two = np.concatenate([loop, loop], axis=1).astype(np.float32)
    chain = [HighpassFilter(28)]
    if track.lofi:
        chain += [
            LowpassFilter(14000 - 6000 * track.lofi),
            Distortion(drive_db=2 + 6 * track.lofi),
        ]
    chain += track.master
    chain += [Compressor(threshold_db=-18, ratio=1.6, attack_ms=25, release_ms=250)]
    two = Pedalboard(chain)(two * 0.5, SR)
    out = two[:, Ls:].astype(np.float64)
    if track.wow:
        out = wow(out, depth=0.0018 * track.wow, flutter=0.00012 * track.wow)
    lu = loudness(out)
    out *= 10 ** ((target_lufs - lu) / 20)
    peak = np.max(np.abs(out))
    ceiling = 10 ** (-1.2 / 20)
    if peak > ceiling:
        out = _soft_limit(out, ceiling)
        lu2 = loudness(out)
        out *= 10 ** ((target_lufs - lu2) / 20)
        out = np.clip(out, -0.99, 0.99)
    return out, L


def _soft_limit(x, ceiling):
    """Pulls peaks over the ceiling down smoothly (a look-ahead limiter)."""
    a = np.max(np.abs(x), axis=0)
    g = np.minimum(1, ceiling / np.maximum(a, 1e-9))
    win = int(0.006 * SR)
    g = minimum_filter1d(g, 2 * win + 1, mode='wrap')
    g = uniform_filter1d(g, win, mode='wrap')
    g = minimum_filter1d(g, win, mode='wrap')
    return x * g


def read_wav(path):
    _, y = wavfile.read(path)
    y = y.astype(np.float64)
    if y.ndim == 1:
        y = np.stack([y, y], axis=1)
    return y.T


def write_wav(path, x):
    wavfile.write(path, SR, x.T.astype(np.float32))


def save_mp3(x, path, kbps=128):
    with tempfile.TemporaryDirectory() as d:
        wav = os.path.join(d, 'x.wav')
        write_wav(wav, x)
        subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-i', wav, '-codec:a', 'libmp3lame', '-b:a', f'{kbps}k',
                        '-ar', str(SR), path], check=True)
