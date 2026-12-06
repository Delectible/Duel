"""Duel's store tracks, written out note by note. Each function returns a
Track for engine.render. Chords are voiced and voice-led by the engine;
melodies, bass lines, comping and grooves are written here."""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np
from pedalboard import Bitcrush, Chorus, Compressor, HighpassFilter, HighShelfFilter, LowpassFilter, LowShelfFilter, PeakFilter

from engine import (
    CONGA,
    GM_BASS,
    GM_FRETLESS,
    GM_KALIMBA,
    GM_MUSICBOX,
    GM_VIBES,
    FHAT,
    HAT,
    KICK,
    NYLON,
    OHAT,
    RIM,
    SALAMANDER,
    SAX,
    BSLAP,
    BSWEEP,
    BTAP,
    SBELL,
    SHAKER,
    SNAP,
    SNARE,
    SRIDE,
    STICK,
    UPRIGHT,
    Clock,
    Part,
    Track,
    at,
    beats_of,
    lowest,
    melody,
    prog_in,
    vinyl,
    voice,
)

VEL = {'X': 116, 'x': 94, 'o': 70, 'g': 44}


@dataclass
class Sec:
    song: 'Song'
    chords: list
    start: float
    end: float


class Song:
    def __init__(self, meter=4):
        self.meter = meter
        self.t = 0.0
        self.chords = []

    def sec(self, text, times=1):
        cs, start = [], self.t
        bars = len(text.strip().strip('|').split('|'))
        for _ in range(times):
            for b, d, c in prog_in(text, self.meter):
                cs.append((self.t + b, d, c))
            self.t += bars * self.meter
        self.chords += cs
        return Sec(self, cs, start, self.t)

    def after(self, beat):
        """The chord after the one at this beat (the loop wraps)."""
        for i, (b, d, c) in enumerate(self.chords):
            if b <= beat < b + d:
                return self.chords[(i + 1) % len(self.chords)][2]
        return self.chords[0][2]


def comp(part, sec, hits, lo=50, hi=72, center=61, v=70, roll=0.0, pedal=False, root=False, bass_lo=36, tones=None):
    prev = part.opts.get('_prev')
    for b, d, c in sec.chords:
        pat = hits.get(d) if isinstance(hits, dict) else hits
        if pat is None:
            pat = [(0, d * 0.95, 1.0)]
        pcs = tones(c) if tones else c.rootless
        vc = voice(pcs, prev, lo, hi, center)
        prev = vc
        for off, dur, vm in pat:
            if off >= d - 1e-6:
                continue
            dur = min(dur, d - off)
            for i, p in enumerate(vc):
                part.add(b + off + i * roll, max(0.1, dur - i * roll), p, v * vm * (0.92 + 0.08 * (i == len(vc) - 1)))
            if root:
                part.add(b + off, dur, lowest(c.bass, bass_lo), v * vm * 0.92)
        if pedal:
            part.pedal.append((b, b + d - 0.04))
    part.opts['_prev'] = prev


def bassline(part, sec, style, lo=33, v=92, rng=None):
    rng = rng or np.random.default_rng(len(part.notes) + 7)
    song = sec.song
    for b, d, c in sec.chords:
        nx = song.after(b)
        r = lowest(c.bass, lo)
        third = r + (3 if c.qual.startswith('m') or c.qual == 'dim7' else 4)
        fifth = r + (6 if 'b5' in c.qual or c.qual == 'dim7' else 7)
        nr = lowest(nx.bass, lo)
        appr = nr - 1 if rng.random() < 0.6 else nr + 1
        if appr > lo + 17:
            appr -= 12
        if style == 'hold':
            part.add(b, d * 0.96, r, v)
        elif style == 'lofi':
            if d >= 4:
                part.add(b, 1.7, r, v)
                part.add(b + 2.5, 0.7, r, v * 0.8)
                if nx.bass != c.bass:
                    part.add(b + 3.5, 0.45, appr, v * 0.72)
                else:
                    part.add(b + 3.5, 0.45, fifth, v * 0.7)
            else:
                part.add(b, d * 0.9, r, v)
        elif style == 'float':
            part.add(b, d * 0.9, r, v)
            if d >= 4:
                part.add(b + 3, 0.9, fifth if rng.random() < 0.5 else r + 12, v * 0.7)
        elif style == 'two':
            if d >= 4:
                part.add(b, 1.9, r, v)
                part.add(b + 2, 1.9, fifth if nx.bass != c.bass or rng.random() < 0.5 else third, v * 0.85)
            else:
                part.add(b, d * 0.95, r, v)
        elif style == 'walk':
            if d >= 4:
                pick = rng.random()
                mid = [third, fifth] if pick < 0.5 else [fifth, r + 9 if not c.qual.startswith('m7b5') else r + 10]
                if pick > 0.85:
                    mid = [r + 12, fifth]
                notes = [r, mid[0], mid[1], appr]
                for k, p in enumerate(notes):
                    part.add(b + k, 0.92, p, v * (1 if k == 0 else 0.84))
            elif d >= 2:
                part.add(b, 0.92, r, v)
                part.add(b + 1, 0.92, appr, v * 0.82)
            else:
                part.add(b, d * 0.9, r, v)
        elif style == 'bossa':
            if d >= 4:
                part.add(b, 1.4, r, v)
                part.add(b + 1.5, 0.45, fifth if fifth < lo + 14 else fifth - 12, v * 0.7)
                part.add(b + 2, 1.4, fifth if fifth < lo + 14 else fifth - 12, v * 0.9)
                part.add(b + 3.5, 0.45, r if nx.bass == c.bass else appr, v * 0.7)
            else:
                part.add(b, d * 0.9, r, v)
        elif style == 'waltz':
            part.add(b, 1.9, r, v)
            part.add(b + 2, 0.9, fifth if fifth < lo + 14 else fifth - 12, v * 0.75)
        elif style == 'island':
            if d >= 4:
                part.add(b, 1.4, r, v)
                part.add(b + 1.5, 0.5, r + 12, v * 0.6)
                part.add(b + 2, 1.0, fifth, v * 0.85)
                part.add(b + 3, 0.5, r, v * 0.7)
                part.add(b + 3.5, 0.45, appr if nx.bass != c.bass else fifth, v * 0.65)
            else:
                part.add(b, d * 0.9, r, v)
        else:
            raise ValueError(style)


def groove(part, start, bars, pats, fill=None, every=4, steps=4, meter=4, skip_last=False):
    per = steps * meter
    for bar in range(bars):
        use = fill if (fill and (bar + 1) % every == 0) else pats
        for key, s in use.items():
            s = s.replace(' ', '').replace('|', '')
            nb = max(1, len(s) // per)
            seg = s[(bar % nb) * per:(bar % nb + 1) * per]
            for i, ch in enumerate(seg):
                if ch in VEL:
                    part.add(start + bar * meter + i / steps, 0.25, key, VEL[ch])


def mel(part, sec, text, v=84, transpose=0, check=True):
    want = sec.end - sec.start
    got = beats_of(text)
    if abs(want - got) > 1e-6:
        raise ValueError(f'{part.name}: melody is {got} beats, the section {want}')
    notes = melody(text, sec.start, v, transpose)
    if check:
        for nt in notes:
            if nt.dur >= 0.75:
                c = at(sec.song.chords, nt.t + 0.01)
                if nt.p % 12 not in c.scale():
                    print(f'    ! {part.name} beat {nt.t:g}: {nt.p} over {c}')
    part.notes += notes


def arp(part, sec, pattern, lo=52, hi=71, center=60, v=72, bass_lo=40, ring=1.0):
    """Fingerpicking: pattern = [(offset, idx)] with idx 'b' (bass root),
    'f' (bass fifth) or an index into the voicing, low to high."""
    prev = part.opts.get('_prev')
    for b, d, c in sec.chords:
        vc = voice(c.rootless, prev, lo, hi, center)
        prev = vc
        r = lowest(c.bass, bass_lo)
        f = r + 7 if r + 7 < bass_lo + 12 else r - 5
        pat = pattern.get(d) if isinstance(pattern, dict) else pattern
        for off, idx in pat:
            if off >= d - 1e-6:
                continue
            dur = max(0.2, (d - off) * ring)
            if idx == 'b':
                part.add(b + off, dur, r, v * 1.05)
            elif idx == 'f':
                part.add(b + off, dur, f, v)
            else:
                part.add(b + off, dur, vc[min(idx, len(vc) - 1)], v * 0.85)
        part.pedal.append((b, b + d - 0.03))
    part.opts['_prev'] = prev


def bossa_guitar(gtr, secs, v=1.0):
    """Bossa guitar: thumb on 1 and 3, fingers on the clave."""
    prev = None
    for sec in secs:
        for b, d, c in sec.chords:
            bar = int(b // 4)
            vc = voice(c.rootless, prev, 52, 70, 61)
            prev = vc
            r = lowest(c.bass, 40)
            f = r + 7 if r + 7 < 52 else r - 5
            if d >= 4:
                gtr.add(b, 1.8, r, 82 * v)
                gtr.add(b + 2, 1.8, f, 74 * v)
                offs = [0, 1.5, 3] if bar % 2 == 0 else [1, 2.5]
            else:
                gtr.add(b, d * 0.9, r, 82 * v)
                offs = [0.5] if d >= 2 else [0]
            for o in offs:
                dur = 0.55 if o < 3 else 0.9
                for i, p in enumerate(vc):
                    gtr.add(b + o + i * 0.015, dur, p, (62 + 4 * i) * v)


def ep(name, **kw):
    kw.setdefault('opts', {})
    return Part(name, 'ep', **kw)


# ======================================================================
# 1. Late Deal: dusty piano beats


def late_deal():
    s = Song()
    intro = s.sec('Abmaj9 | Gm7 | Fm9 | Bb13')
    a = s.sec('Abmaj9 | Gm7 | Fm9 | Bb13', 2)
    b = s.sec('Cm9 | Fm9 | Abmaj7 | Bb13sus Bb7b9', 2)
    a2 = s.sec('Abmaj9 | Gm7 | Fm9 | Bb13', 2)
    c = s.sec('Abmaj9 | Abm9 | Gm7 | C7b9 | Fm9 | Bb13 | Ebmaj9 | Bb13sus')
    brk = s.sec('Cm9 | Abmaj9 | Fm9 | Bb13sus')

    keys = Part('keys', SALAMANDER, level=-1, width=0.7, pan=-0.05, rev=0.22, fx=[LowpassFilter(6500), LowShelfFilter(200, -3)], duck=0.25)
    lead = Part('lead', SALAMANDER, level=0, width=0.6, pan=0.08, rev=0.28, fx=[LowpassFilter(7500)])
    bass = Part('bass', 'sub', level=-8, rev=0.0, opts={'pluck': 0.3})
    kit = Part('drums', 'drums', level=-2, rev=0.05, room=0.25, jitter=0.004,
               fx=[Bitcrush(bit_depth=12), LowpassFilter(7000), Compressor(-16, 3, 5, 120)])
    pad = Part('pad', 'pad', level=-13, rev=0.4, duck=0.35, opts={'warm': 0.45, 'attack': 1.5})
    hits = {4: [(0, 2.6, 1.0), (2.75, 1.2, 0.72)], 2: [(0, 1.8, 1.0)]}
    for sec in (intro, a, b, a2, c, brk):
        comp(keys, sec, hits, lo=51, hi=70, center=60, v=66, roll=0.03, pedal=True)
    for sec in (b, c):
        comp(pad, sec, {4: [(0, 4, 1)], 2: [(0, 2, 1)]}, lo=55, hi=76, center=66, v=70)
    for sec in (a, b, a2, c, brk):
        bassline(bass, sec, 'lofi', lo=31)
    pats = {
        KICK: 'x......o..x..... x.o.......x....o',
        SNARE: '....X.......X..g ....X.......X...',
        HAT: 'x.o.x.ogx.o.x.o. x.o.x.o.x.ogx.o.',
    }
    fill = {KICK: 'x......o..x.....', SNARE: '....X.......X.gg', HAT: 'x.o.x.o.x.o.o.o.', OHAT: '..............o.'}
    for sec in (a, b, a2, c):
        groove(kit, sec.start, int((sec.end - sec.start) / 4), pats, fill, every=8)
    groove(kit, brk.start, 4, {HAT: '..o...o...o...o.'})
    mel(lead, b, ' r:.5 G5:.5 Bb5:.5 G5:.75 F5:.25 D5:1.5   r:.5 Ab5:.5 G5:.5 F5:.5 Eb5:1 C5:1 '
                 ' r:.5 Eb5:.5 G5:.5 Bb5:.75 Ab5:.25 G5:1.5   F5:1 Eb5:.5 C5:.5 D5:1.5 r:.5 '
                 ' r:.5 G5:.5 Bb5:.5 C6:.75 Bb5:.25 G5:1.5   r:.5 Ab5:.5 C6:.5 Bb5:.5 Ab5:.75 G5:.25 F5:1 '
                 ' Eb5:.5 F5:.5 G5:1 r:.5 C5:.5 Eb5:1   F5:2 D5:1.5 r:.5', v=74)
    mel(lead, a2, ' r:1 Eb5:.5 G5:.5 Bb5:1 G5:1   F5:.75 G5:.25 F5:.5 D5:.5 Bb4:2 '
                  ' r:.5 C5:.5 Eb5:.5 F5:.5 G5:1 Eb5:1   F5:1.5 D5:.5 C5:1 r:1 '
                  ' r:1 C6:.5 Bb5:.5 G5:1 Eb5:1   F5:.5 G5:.5 Bb5:.5 D6:1.5 r:1 '
                  ' C6:.75 Bb5:.25 Ab5:.5 G5:.5 F5:1 Eb5:1   F5:1 G5:.5 F5:.5 D5:2', v=72)
    mel(lead, c, ' G5:1.5 Eb5:.5 C5:1 Eb5:1   Gb5:1.5 Eb5:.5 Cb5:1 Bb4:1 '
                 ' Bb4:.5 D5:.5 F5:.5 G5:.5 Bb5:2   Bb5:.75 G5:.25 E5:1 Db5:1 C5:1 '
                 ' r:.5 C5:.5 Eb5:.5 G5:.5 Ab5:1 G5:1   F5:1 D5:.5 F5:.5 G5:1 Ab5:1 '
                 ' G5:2 F5:.5 D5:.5 Bb4:1   r:1 C5:.5 Eb5:.5 F5:2', v=74)
    return Track('late_deal', 'Late Deal', 'Dusty piano beats', Clock(76, 0.6, 0.25), s.t,
                 [keys, lead, pad, bass, kit], texture=vinyl, texture_db=-24, wow=1.0, lofi=0.55, seed=11)


# ======================================================================
# 3. Nylon Sunday: bossa nova


def nylon_sunday():
    s = Song()
    intro = s.sec('Cmaj7#11 | B7b9 | Em9 | E7b9')
    A = 'Am9 | D9 | Gmaj9 | Cmaj7#11 | F#m7b5 | B7b9 | Em9 | E7b9'
    B = 'Cmaj9 | Cm6 | Bm7 | E7b9 | Am9 | D13 | Gmaj9 | Bm7b5 E7b9'
    a1 = s.sec(A)
    a2 = s.sec(A)
    b1 = s.sec(B)
    a3 = s.sec(A)
    b2 = s.sec(B)

    gtr = Part('guitar', NYLON, level=-1, pan=-0.12, rev=0.2, room=0.15, jitter=0.007,
               fx=[HighpassFilter(70), PeakFilter(250, -2, 1)])
    vibes = Part('vibes', GM_VIBES, level=-2, pan=0.15, rev=0.3, fx=[LowpassFilter(8000)])
    keys = ep('ep', level=-3, pan=0.1, rev=0.3, opts={'bright': 0.8, 'trem': (4.5, 0.25)}, fx=[Chorus(0.6, 0.2, 7, 0.3, 0.5)])
    bass = Part('bass', GM_BASS, level=-5, rev=0.06, fx=[LowpassFilter(1800)])
    perc = Part('perc', 'drums', level=-9, rev=0.1, room=0.3, jitter=0.004, fx=[LowpassFilter(10000)],
                opts={'kick_hz': 55, 'kick_decay': 0.2})
    bossa_guitar(gtr, (intro, a1, a2, b1, a3, b2))
    for sec in (a1, a2, b1, a3, b2):
        bassline(bass, sec, 'bossa', lo=31, v=86)
        groove(perc, sec.start, 8, {
            SHAKER: 'x.oox.oox.oox.oo',
            RIM: '..x..x....x...x. ..x...x...x.....',
            KICK: 'o.....g.o.....g.',
        })
    A1 = (' E5:1.5 D5:.5 C5:1 B4:1   A4:2.5 r:.5 F#4:.5 A4:.5   B4:1.5 A4:.5 B4:1 D5:1   E5:3 r:1 '
          ' r:.5 A4:.5 C5:.5 E5:.5 D5:1 C5:1   B4:1.5 C5:.5 A4:1 F#4:1   G4:1.5 F#4:.5 G4:1 B4:1 '
          ' G#4:1.5 B4:.5 D5:1 F5:1')
    A2 = (' E5:1.5 D5:.5 C5:1 B4:.5 C5:.5   A4:3 r:1   B4:1.5 A4:.5 B4:.5 D5:1.5   G5:1.5 F#5:.5 E5:2 '
          ' r:.5 C5:.5 E5:.5 A5:.5 F#5:1 E5:1   D#5:1.5 C5:.5 B4:1 A4:1   B4:3 r:1 '
          ' G#4:1 B4:1 D5:1 F5:1')
    BM = (' G5:1.5 E5:.5 D5:1 B4:1   Eb5:2.5 r:.5 D5:.5 C5:.5   D5:1.5 B4:.5 F#4:1 A4:1 '
          ' G#4:1.5 B4:.5 D5:1 C5:1   B4:1.5 A4:.5 C5:1 E5:1   D5:1 B4:1 A4:1 F#4:1 '
          ' G4:1.5 A4:.5 B4:1 D5:1   D5:1 F5:1 E5:1 G#4:1')
    mel(vibes, a2, A1, v=80)
    mel(vibes, b1, BM, v=80)
    mel(keys, a3, A2, v=78)
    mel(vibes, b2, BM, v=78)
    return Track('nylon_sunday', 'Nylon Sunday', 'Bossa nova guitar', Clock(112, 0.5, 0.5), s.t,
                 [gtr, vibes, keys, bass, perc], hall=2.2, wow=0.2, seed=31)


# ======================================================================
# 4. Ghost Light: dreamy keys and a music box


def ghost_light():
    s = Song()
    intro = s.sec('Dbmaj9 | Bbm9 | Gbmaj9 | Ab13sus')
    A = 'Dbmaj9 | Bbm9 | Gbmaj9 | Ab13sus'
    a1 = s.sec(A, 2)
    b1 = s.sec('Ebm9 | Ab13 | Fm7 | Bbm9 | Gbmaj9 | Fm7 | Ebm9 | Ab13sus')
    a2 = s.sec(A, 2)
    brk = s.sec('Gbmaj7#11 | Fm7 | Ebm9 | Ab13sus')

    keys = ep('ep', level=-1, pan=0, rev=0.38, duck=0.2, opts={'bright': 0.7, 'trem': (3.0, 0.35)},
              fx=[Chorus(0.4, 0.25, 8, 0.25, 0.5), LowpassFilter(7000)])
    box = Part('musicbox', GM_MUSICBOX, level=-3, pan=0.2, rev=0.5, fx=[LowpassFilter(9000), HighpassFilter(300)])
    pad = Part('pad', 'pad', level=-10, rev=0.6, duck=0.3, opts={'warm': 0.5, 'attack': 2.0, 'release': 2.5})
    bass = Part('bass', 'sub', level=-6, opts={'pluck': 0.5})
    kit = Part('drums', 'drums', level=-6, rev=0.15, room=0.2, jitter=0.005,
               fx=[Bitcrush(bit_depth=12), LowpassFilter(6500)], opts={'kick_decay': 0.3})
    hits = {4: [(0, 2.5, 1.0), (2.75, 1.25, 0.66)]}
    for sec in (intro, a1, b1, a2, brk):
        comp(keys, sec, hits, lo=51, hi=72, center=61, v=74, roll=0.02)
        comp(pad, sec, {4: [(0, 4, 1)]}, lo=56, hi=79, center=68, v=70)
    for sec in (a1, b1, a2):
        bassline(bass, sec, 'float', lo=31)
        groove(kit, sec.start, int((sec.end - sec.start) / 4), {
            KICK: 'x.........o..... x.........o...o.',
            RIM: '....x.......x...',
            SHAKER: 'o.g.o.g.o.g.o.go',
        })
    bassline(bass, brk, 'hold', lo=31, v=70)
    mel(box, b1, ' Bb5:1 Db6:1 F6:1.5 Eb6:.5   C6:1.5 Bb5:.5 F5:2   Ab5:1 C6:1 Eb6:1.5 C6:.5   Bb5:2 r:1 Ab5:.5 Bb5:.5 '
                 ' Db6:1.5 Bb5:.5 Ab5:1 F5:1   Ab5:1.5 Bb5:.5 C6:1 Ab5:1   Gb5:1.5 F5:.5 Eb5:1 Db5:1   Eb5:3 r:1', v=70)
    mel(box, a2, ' F5:1.5 Ab5:.5 C6:1 Eb6:1   Db6:2 C6:1 Ab5:1   Bb5:1.5 Ab5:.5 F5:1 Db5:1   Eb5:2.5 r:1.5 '
                 ' F5:1 Ab5:1 Eb6:1.5 Db6:.5   C6:1.5 Bb5:.5 F5:2   Gb5:1 F5:.5 Gb5:.5 Ab5:1 Bb5:1   Ab5:3 r:1', v=68)
    return Track('ghost_light', 'Ghost Light', 'Dreamy keys, music box', Clock(70, 0.56, 0.25), s.t,
                 [keys, box, pad, bass, kit], texture=vinyl, texture_db=-30, hall=3.4, wow=0.8, lofi=0.35, seed=41)


# ======================================================================
# 6. Small Blind: bouncy chillhop


def small_blind():
    s = Song()
    intro = s.sec('Ebm9 | Ab13 | Dbmaj9 | Gbmaj7 F7#9')
    A = 'Ebm9 | Ab13 | Dbmaj9 | Bbm9 | Ebm9 | Ab13 | Dbmaj9 | Gbmaj7 F7#9'
    B = 'Bbm9 | Gbmaj9 | Ebm9 | F7alt | Bbm9 | Gbmaj9 | Ebm9 | Ab13sus Ab13'
    a1 = s.sec(A)
    b1 = s.sec(B)
    a2 = s.sec(A)
    b2 = s.sec(B)

    keys = ep('ep', level=-1, pan=-0.1, rev=0.25, duck=0.3, opts={'bright': 1.0, 'trem': (5.0, 0.2)},
              fx=[Chorus(0.8, 0.2, 7, 0.2, 0.4), LowpassFilter(8000)])
    vibes = Part('vibes', GM_VIBES, level=-1, pan=0.15, rev=0.28, fx=[LowpassFilter(8500)])
    bass = Part('bass', 'sub', level=-5, opts={'pluck': 0.2})
    kit = Part('drums', 'drums', level=-1, rev=0.04, room=0.22, jitter=0.004,
               fx=[Bitcrush(bit_depth=12), LowpassFilter(8000), Compressor(-15, 3, 4, 100)],
               opts={'snare_decay': 0.12, 'hat_decay': 0.03})
    hits = {4: [(0, 1.4, 1.0), (1.75, 0.5, 0.7), (2.5, 1.4, 0.85)], 2: [(0, 1.2, 1.0), (1.5, 0.45, 0.7)]}
    for sec in (intro, a1, b1, a2, b2):
        comp(keys, sec, hits, lo=51, hi=72, center=61, v=74, roll=0.01)
    for sec in (a1, b1, a2, b2):
        bassline(bass, sec, 'lofi', lo=31, v=96)
        groove(kit, sec.start, 8, {
            KICK: 'x.....x...x..... x.....x..x.x....',
            SNARE: '....X.......X... ....X.......X..g',
            SNAP: '....o.......o...',
            HAT: 'x.oxx.o.x.oxx.o. x.oxx.o.x.oxx.oo',
        }, fill={KICK: 'x.....x...x.....', SNARE: '....X.......X.gg', HAT: 'x.o.x.o.x.o.x...', OHAT: '............o...'}, every=8)
    groove(kit, intro.start, 4, {HAT: '..o...o...o...o.', SNAP: '....o.......o...'})
    mel(vibes, b1, ' r:.5 F5:.5 Ab5:.5 Bb5:.25 C6:.75 Bb5:.5 F5:1   r:.5 Db5:.5 F5:.5 Ab5:.5 Bb5:1 Ab5:1 '
                   ' Gb5:.75 F5:.25 Eb5:.5 Db5:.5 Bb4:2   A4:1 Db5:1 Eb5:1 Gb5:1 '
                   ' r:.5 F5:.5 Ab5:.5 Bb5:.5 Db6:1 C6:1   Bb5:.75 Ab5:.25 F5:1 Db5:1 F5:1 '
                   ' Gb5:1 F5:.5 Eb5:.5 Db5:1 Eb5:1   Eb5:2 C5:1 Eb5:1', v=80)
    mel(vibes, a2, ' r:.5 Bb4:.5 Db5:.5 Eb5:.5 Gb5:1 F5:1   Eb5:.75 C5:.25 Eb5:.5 F5:1.5 r:1 '
                   ' r:.5 F5:.5 Ab5:.5 C6:.5 Ab5:1 F5:1   Db6:1.5 C6:.5 Bb5:1 Ab5:1 '
                   ' Gb5:1 Bb5:1 Db6:.75 C6:.25 Bb5:1   C6:1 Bb5:.5 Ab5:.5 F5:2 '
                   ' Ab5:.75 F5:.25 Eb5:.5 Db5:.5 C5:1 Db5:1   Bb4:1 Db5:1 A4:1 C5:1', v=80)
    mel(keys, b2, ' r:.5 F5:.5 Ab5:.5 Bb5:.25 C6:.75 Bb5:.5 F5:1   r:.5 Db5:.5 F5:.5 Ab5:.5 Bb5:1 Ab5:1 '
                  ' Gb5:.75 F5:.25 Eb5:.5 Db5:.5 Bb4:2   A4:1 Db5:1 Eb5:1 Gb5:1 '
                  ' r:.5 F5:.5 Ab5:.5 Bb5:.5 Db6:1 C6:1   Bb5:.75 Ab5:.25 F5:1 Db5:1 F5:1 '
                  ' Gb5:1 F5:.5 Eb5:.5 Db5:1 Eb5:1   Eb5:2 C5:1 Eb5:1', v=76)
    return Track('small_blind', 'Small Blind', 'Bouncy chillhop', Clock(86, 0.6, 0.25), s.t,
                 [keys, vibes, bass, kit], texture=vinyl, texture_db=-26, wow=0.7, lofi=0.45, seed=61)


# ======================================================================
# 7. Riverboat: a slow acoustic waltz


def riverboat():
    s = Song(meter=3)
    intro = s.sec('Gmaj7 | Em9 | Cmaj9 | D9sus')
    A = 'Gmaj7 | Em9 | Cmaj9 | D9sus | Bm7 | Em9 | Am9 | D7'
    B = 'Cmaj7 | Cm6 | Bm7 | E7b9 | Am9 | D13 | Gmaj7 | D7sus'
    a1 = s.sec(A)
    a2 = s.sec(A)
    b1 = s.sec(B)
    a3 = s.sec(A)
    b2 = s.sec(B)

    gtr = Part('guitar', NYLON, level=-1, pan=-0.15, rev=0.22, room=0.15, jitter=0.008, fx=[HighpassFilter(70)])
    piano = Part('piano', UPRIGHT, level=0, pan=0.12, rev=0.3, jitter=0.01, fx=[LowpassFilter(9000)])
    bass = Part('bass', GM_FRETLESS, level=-7, rev=0.1, fx=[LowpassFilter(1500)])
    perc = Part('perc', 'drums', level=-12, rev=0.15, room=0.3, fx=[LowpassFilter(9000)])
    pattern = [(0, 'b'), (0.5, 0), (1, 1), (1.5, 2), (2, 3), (2.5, 1)]
    for sec in (intro, a1, a2, b1, a3, b2):
        arp(gtr, sec, pattern, lo=52, hi=72, center=62, v=70, bass_lo=40, ring=1.0)
    for sec in (a2, b1, a3, b2):
        bassline(bass, sec, 'waltz', lo=31, v=80)
        groove(perc, sec.start, 8, {SHAKER: 'x.o.o.o.o.o.', CONGA: 'g.....g.o...'}, steps=4, meter=3)
    A1 = (' B4:2 D5:1   F#5:1.5 E5:.5 D5:1   E5:2 D5:1   A4:3 '
          ' B4:2 D5:1   G5:1.5 F#5:.5 E5:1   C5:2 B4:1   A4:2 r:1')
    A2 = (' B4:1.5 C5:.5 D5:1   G5:2 F#5:1   E5:2 G5:1   E5:1.5 D5:.5 C5:1 '
          ' D5:2 B4:1   E5:1 G5:1 B5:1   A5:1.5 G5:.5 E5:1   F#5:2 r:1')
    BM = (' G5:2 E5:1   Eb5:2 C5:1   D5:2 B4:1   G#4:1 B4:1 D5:1 '
          ' C5:2 B4:1   A4:1 B4:1 C5:1   B4:2 A4:1   G4:3')
    mel(piano, a1, A1, v=70)
    mel(piano, a2, A2, v=72)
    mel(piano, b1, BM, v=70)
    mel(piano, a3, A1, v=70, transpose=12)
    mel(piano, b2, BM, v=70)
    return Track('riverboat', 'Riverboat', 'Acoustic waltz', Clock(84, 0.54, 0.5), s.t,
                 [gtr, piano, bass, perc], hall=2.4, wow=0.25, seed=71, meter=3)


# ======================================================================
# 10. Golden Hour: kalimba and nylon at sunset


def golden_hour():
    s = Song()
    intro = s.sec('Fmaj7 | Am7 | Bbmaj7 | C9sus')
    A = 'Fmaj7 | Am7 | Bbmaj7 | C9sus | Dm9 | Bbmaj9 | Gm9 | C9sus'
    B = 'Bbmaj9 | C9sus | Am7 | Dm9 | Gm9 | Am7 | Bbmaj7 | C9sus'
    a1 = s.sec(A)
    a2 = s.sec(A)
    b1 = s.sec(B)
    a3 = s.sec(A)
    brk = s.sec('Bbmaj9 | Am7 | Gm9 | C9sus')

    gtr = Part('guitar', NYLON, level=-2, pan=-0.15, rev=0.2, room=0.15, jitter=0.007, fx=[HighpassFilter(80)])
    kal = Part('kalimba', GM_KALIMBA, level=-1, pan=0.15, rev=0.35, fx=[LowpassFilter(8000)])
    keys = ep('ep', level=-6, pan=0.1, rev=0.35, opts={'bright': 0.6, 'trem': (4.0, 0.2)}, fx=[LowpassFilter(6000)])
    pad = Part('pad', 'pad', level=-13, rev=0.5, opts={'warm': 0.5, 'attack': 2.0})
    bass = Part('bass', GM_FRETLESS, level=-6, rev=0.06, fx=[LowpassFilter(1600)])
    perc = Part('perc', 'drums', level=-9, rev=0.12, room=0.3, jitter=0.005, fx=[LowpassFilter(10000)],
                opts={'conga_hz': 300, 'kick_decay': 0.22})
    pattern = [(0, 'b'), (0.5, 1), (0.75, 2), (1.5, 3), (2, 'f'), (2.5, 1), (2.75, 2), (3.5, 3)]
    for sec in (intro, a1, a2, b1, a3, brk):
        arp(gtr, sec, pattern, lo=53, hi=72, center=62, v=66, bass_lo=40, ring=0.9)
    for sec in (a2, b1, a3):
        comp(pad, sec, {4: [(0, 4, 1)]}, lo=55, hi=77, center=66, v=66)
    for sec in (a1, a2, b1, a3):
        bassline(bass, sec, 'island', lo=29, v=84)
        groove(perc, sec.start, 8, {
            SHAKER: 'x.o.x.oox.o.x.oo',
            CONGA: '......o...o.o... ..o...o...o.oo..',
            KICK: 'o.......o.......',
            RIM: '....o.......o...',
        })
    AM = (' r:.5 C5:.5 F5:.5 A5:.5 G5:1 E5:1   E5:1.5 C5:.5 A4:2   r:.5 D5:.5 F5:.5 A5:.5 C6:1 A5:1   G5:1.5 F5:.5 D5:2 '
          ' r:.5 A4:.5 C5:.5 E5:.5 F5:1 E5:1   D5:1.5 C5:.5 A4:2   r:.5 Bb4:.5 D5:.5 F5:.5 A5:1 G5:1   F5:2 D5:1 C5:1')
    BM = (' F5:1.5 A5:.5 C6:2   Bb5:1.5 G5:.5 F5:2   E5:1.5 G5:.5 A5:1 C6:1   A5:1.5 F5:.5 E5:2 '
          ' D5:1 F5:1 Bb5:1.5 A5:.5   G5:1.5 E5:.5 C5:2   D5:1 F5:1 A5:1 C6:1   Bb5:1 G5:1 F5:2')
    mel(kal, a2, AM, v=80)
    mel(kal, b1, BM, v=80)
    mel(kal, a3, AM, v=78)
    mel(keys, a3, AM, v=70, transpose=-12, check=False)
    return Track('golden_hour', 'Golden Hour', 'Kalimba at sunset', Clock(92, 0.53, 0.25), s.t,
                 [gtr, kal, keys, pad, bass, perc], hall=2.6, wow=0.4, lofi=0.2, seed=101)


# ======================================================================
# Second round (Luca kept six; these are the next ten to choose from).
# Jazzy, and no brushes: our own ride, cross-stick and dusty kits.


def brush_kit(name='brushes', level=-11, dark=5200, **opts):
    return Part(name, 'drums', level=level, rev=0.16, room=0.3, jitter=0.007, vjitter=6,
                fx=[HighpassFilter(120), LowpassFilter(dark), Compressor(-20, 2, 10, 160)], opts=opts)


def brushes(part, sec, style='swing', meter=4, v=1.0, rng=None):
    """Brushes as a drummer plays them: the left hand sweeps the head in time
    (one stroke a beat at a ballad, one every two beats or a bar when it
    moves), the right taps the swing pattern, a little heavier on 2 and 4."""
    rng = rng or np.random.default_rng(len(part.notes) + 3)
    bars = int(round((sec.end - sec.start) / meter))
    for bar in range(bars):
        b = sec.start + bar * meter
        if style == 'ballad':
            for k in range(meter):
                part.add(b + k, 0.95, BSWEEP, (62 if k % 2 == 0 else 74) * v)
            for k in (1, 3):
                part.add(b + k, 0.25, BTAP, 58 * v)
        elif style == 'waltz':
            part.add(b, 2.9, BSWEEP, 70 * v)
            for off, vel in ((0, 66), (1, 58), (1.5, 44), (2, 58), (2.5, 44)):
                part.add(b + off, 0.25, BTAP, vel * v)
        else:
            part.add(b, 1.95, BSWEEP, 68 * v)
            part.add(b + 2, 1.95, BSWEEP, 72 * v)
            for off, vel in ((0, 60), (1, 74), (1.5, 48), (2, 60), (3, 74), (3.5, 48)):
                part.add(b + off, 0.25, BTAP, vel * v)
        # the foot hat on the backbeat (2 and 4, or 2 and 3 in a waltz)
        for k in ((1, 2) if meter == 3 else (1, 3)):
            part.add(b + k, 0.2, FHAT, 40 * v)
        if bar % 8 == 7:
            part.add(b + meter - 0.5, 0.25, BSLAP, 70 * v)


def soft_kit(name='drums', level=-6, dark=6000, **opts):
    return Part(name, 'drums', level=level, rev=0.1, room=0.25, jitter=0.006,
                fx=[LowpassFilter(dark), Compressor(-18, 2.5, 8, 150)], opts=opts)


def dusty_kit(name='drums', level=-2, dark=7000, **opts):
    return Part(name, 'drums', level=level, rev=0.05, room=0.25, jitter=0.004,
                fx=[Bitcrush(bit_depth=12), LowpassFilter(dark), Compressor(-16, 3, 5, 120)], opts=opts)


def ride_kit(name='ride', level=-9):
    """The ride on its own part, so it can sit lower and darker than the kit."""
    return Part(name, 'drums', level=level, pan=0.12, rev=0.18, room=0.2, jitter=0.005,
                fx=[HighpassFilter(280), LowpassFilter(6800)])


# ----------------------------------------------------------------------
# Smoke Rings (again): the tenor ballad, brushes swapped for a soft beat


def smoke_rings():
    s = Song()
    intro = s.sec('Gm9 | C13 | Fmaj9 | Gm9 C7b9')
    A = 'Fmaj9 | Bb13 | Am7 | D7b9 | Gm9 | C13 | Fmaj9 Dm9 | Gm9 C7b9'
    B = 'Bbmaj9 | Bbm9 Eb13 | Am7 | Abdim7 | Gm9 | C13sus C7b9 | Fmaj9 | Gm9 C7b9'
    a1 = s.sec(A)
    b1 = s.sec(B)
    a2 = s.sec(A)
    b2 = s.sec(B)

    piano = Part('piano', SALAMANDER, level=-2, width=0.7, pan=-0.1, rev=0.3, fx=[LowpassFilter(8000)], duck=0.15)
    sax = Part('sax', SAX, level=1, pan=0.08, rev=0.35, vibrato=True, jitter=0.01,
               fx=[HighpassFilter(120), PeakFilter(2800, -2, 1.0), LowpassFilter(9000)])
    lead = Part('lead', SALAMANDER, level=-1, width=0.6, pan=0.05, rev=0.32, fx=[LowpassFilter(8500)])
    bass = Part('bass', GM_BASS, level=-3, pan=0.05, rev=0.08, fx=[LowpassFilter(2500), LowShelfFilter(120, 2)])
    kit = brush_kit()
    feet = soft_kit('feet', level=-11, kick_hz=48, kick_decay=0.32)
    hits = {4: [(0, 2.9, 1.0), (2.5, 1.4, 0.62)], 2: [(0, 1.9, 1.0)]}
    for sec in (intro, a1, b1, a2, b2):
        comp(piano, sec, hits, lo=50, hi=69, center=59, v=60, roll=0.04, pedal=True)
    for sec in (a1, b1, a2):
        bassline(bass, sec, 'two', lo=28)
    bassline(bass, b2, 'walk', lo=28)
    for sec in (a1, b1, a2, b2):
        brushes(kit, sec, 'ballad')
        groove(feet, sec.start, 8, {KICK: 'o.......g.......'})
    brushes(kit, intro, 'ballad', v=0.7)
    mel(sax, a1, ' r:.5 C4:.5 F4:.5 G4:.5 A4:2   G4:1 F4:.5 D4:.5 Ab4:1.5 r:.5 '
                 ' G4:.5 A4:.5 C5:1 B4:.5 A4:.5 E4:1   F#4:1.5 Eb4:.5 D4:2 '
                 ' r:.5 D4:.5 F4:.5 A4:.5 Bb4:1.5 A4:.5   G4:1 E4:1 A4:2 '
                 ' F4:1 E4:1 D4:.5 F4:.5 A4:1   Bb4:1 A4:.5 G4:.5 E4:1.5 r:.5', v=80)
    mel(sax, b1, ' r:.5 F4:.5 A4:.5 C5:.5 D5:2   Db5:1 C5:.5 Bb4:.5 G4:1.5 F4:.5 '
                 ' E4:.5 G4:.5 A4:.5 C5:.5 B4:1.5 A4:.5   Ab4:1 F4:1 D4:1 B3:1 '
                 ' A3:.5 Bb3:.5 D4:.5 F4:.5 A4:2   G4:1 F4:1 E4:1 Db4:1 '
                 ' C4:1.5 F4:.5 E4:2   D4:1 F4:.5 A4:.5 G4:1 r:1', v=80)
    mel(lead, a2, ' r:.5 C5:.5 F5:.5 G5:.5 A5:2   G5:1 F5:.5 D5:.5 Ab5:1.5 r:.5 '
                  ' G5:.5 A5:.5 C6:1 B5:.5 A5:.5 E5:1   F#5:1.5 Eb5:.5 D5:2 '
                  ' r:.5 D5:.5 F5:.5 A5:.5 Bb5:1.5 A5:.5   G5:1 E5:1 A5:2 '
                  ' F5:1 E5:1 D5:.5 F5:.5 A5:1   Bb5:1 A5:.5 G5:.5 E5:1.5 r:.5', v=70)
    mel(sax, b2, ' r:.5 F4:.5 A4:.5 C5:.5 D5:2   Db5:1 C5:.5 Bb4:.5 G4:1.5 F4:.5 '
                 ' E4:.5 G4:.5 A4:.5 C5:.5 B4:1.5 A4:.5   Ab4:1 F4:1 D4:1 B3:1 '
                 ' A3:.5 Bb3:.5 D4:.5 F4:.5 A4:2   G4:1 F4:1 E4:1 Db4:1 '
                 ' C4:1.5 F4:.5 E4:2   D4:1.5 r:2.5', v=78)
    return Track('smoke_rings', 'Smoke Rings', 'Slow tenor sax', Clock(64, 0.64, 0.5), s.t,
                 [piano, sax, lead, bass, kit, feet], texture=vinyl, texture_db=-30, hall=2.8, wow=0.4, lofi=0.25, seed=21)


# ----------------------------------------------------------------------
# Cool Hand (again): vibes swing on a ride cymbal


def cool_hand():
    s = Song()
    intro = s.sec('Am7b5 | D7b9 | Gm9 | G7b9')
    A = 'Cm9 | F13 | Bbmaj9 | Ebmaj7#11 | Am7b5 | D7b9 | Gm9 | G7b9'
    B = 'Ebmaj9 | Ebm9 Ab13 | Dm7 | G7alt | Cm9 | F13 | Bbmaj9 | Dm7b5 G7b9'
    a1 = s.sec(A)
    b1 = s.sec(B)
    a2 = s.sec(A)
    b2 = s.sec(B)
    a3 = s.sec(A)

    piano = Part('piano', SALAMANDER, level=-3, width=0.7, pan=-0.12, rev=0.22, fx=[LowpassFilter(9000)])
    vibes = Part('vibes', GM_VIBES, level=0, pan=0.15, rev=0.3, fx=[LowpassFilter(9000)])
    solo = Part('solo', SALAMANDER, level=-1, width=0.6, pan=-0.05, rev=0.25)
    bass = Part('bass', GM_BASS, level=-3, rev=0.06, fx=[LowpassFilter(2500), LowShelfFilter(120, 2)])
    ride = ride_kit(level=-16)
    brush = brush_kit()
    kit = soft_kit(level=-8, dark=5500, kick_hz=52, kick_decay=0.25, hat_decay=0.03)
    hits = {4: [(0, 0.9, 0.8), (1.5, 1.4, 1.0)], 2: [(0, 0.9, 0.85), (1.5, 0.45, 0.7)]}
    for i, sec in enumerate((intro, a1, b1, a2, b2, a3)):
        comp(piano, sec, hits if i % 2 else {4: [(0, 1.4, 0.9), (2.5, 1.2, 1.0)], 2: [(0, 1.4, 0.9)]},
             lo=50, hi=68, center=58, v=60, roll=0.01)
    for sec in (intro, a1, b1, a2, b2, a3):
        bassline(bass, sec, 'walk' if sec is not intro else 'two', lo=28, v=90)
    for sec in (a1, b1, a2, b2, a3):
        brushes(brush, sec)
        groove(ride, sec.start, 8, {SRIDE: 'g.......g.......'})
        groove(kit, sec.start, 8, {KICK: 'g.......g.......', STICK: '................ ..........g.....'})
    brushes(brush, intro, v=0.7)
    AM = (' r:.5 G4:.5 Bb4:.5 D5:.5 Eb5:1.5 D5:.5   C5:1 A4:1 D5:1.5 r:.5   r:.5 F4:.5 A4:.5 C5:.5 D5:2 '
          ' Bb4:1 G4:1 A4:1.5 r:.5   r:.5 C5:.5 Eb5:.5 G5:.5 F5:1 Eb5:1   F#4:1 A4:1 C5:1 Eb5:1 '
          ' D5:1.5 Bb4:.5 A4:1 G4:1   B4:1.5 Ab4:.5 G4:1 r:1')
    BM = (' r:.5 Bb4:.5 D5:.5 F5:.5 G5:2   Gb5:1 F5:.5 Db5:.5 C5:1 Eb5:1   F5:1.5 E5:.5 D5:1 A4:1 '
          ' B4:1 Db5:1 F5:1 Eb5:1   D5:1.5 Eb5:.5 G5:2   F5:1 Eb5:.5 D5:.5 C5:1 A4:1 '
          ' Bb4:1.5 C5:.5 D5:1 F5:1   C5:1 Ab4:1 B4:1 D5:1')
    SOLO = (' Eb5:.5 D5:.5 C5:.5 Bb4:.5 G4:1 Bb4:1   A4:.5 C5:.5 Eb5:.5 G5:.5 F5:1 D5:1   C5:1.5 Bb4:.5 A4:1 F4:1 '
            ' G4:.5 Bb4:.5 D5:.5 F5:.5 G5:2   Eb5:1 C5:.5 A4:.5 G4:2   F#4:.5 A4:.5 C5:.5 Eb5:.5 D5:2 '
            ' Bb4:1 A4:.5 Bb4:.5 D5:1 F5:1   F5:1 D5:1 B4:1 G4:1')
    mel(vibes, a1, AM, v=82)
    mel(vibes, b1, BM, v=82)
    mel(solo, a2, SOLO, v=74)
    mel(vibes, b2, BM, v=80)
    mel(vibes, a3, AM, v=80)
    return Track('cool_hand', 'Cool Hand', 'Vibes and brushes', Clock(100, 0.64, 0.5), s.t,
                 [piano, vibes, solo, bass, brush, ride, kit], hall=2.4, wow=0.2, lofi=0.12, seed=91)


# ----------------------------------------------------------------------
# Night Owl: a jazz-hop piano trio in C minor


def night_owl():
    s = Song()
    A = 'Cm9 | Abmaj7 | Fm9 | G7alt'
    B = 'Ebmaj9 | Dm7b5 G7b9 | Cm9 | Bbm9 Eb13 | Abmaj9 | Fm9 | Dm7b5 | G7alt'
    intro = s.sec(A)
    a1 = s.sec(A, 2)
    b1 = s.sec(B)
    a2 = s.sec(A, 2)
    b2 = s.sec(B)

    keys = Part('keys', SALAMANDER, level=-2, width=0.7, pan=-0.08, rev=0.22, duck=0.25,
                fx=[LowpassFilter(6000), LowShelfFilter(200, -3)])
    lead = Part('lead', SALAMANDER, level=0, width=0.6, pan=0.06, rev=0.26, fx=[LowpassFilter(7500)])
    bass = Part('bass', GM_BASS, level=-3, rev=0.04, fx=[LowpassFilter(1800), LowShelfFilter(100, 3)])
    kit = dusty_kit(level=-2, snare_decay=0.13, kick_decay=0.28)
    hits = {4: [(0, 1.6, 1.0), (1.75, 0.4, 0.55), (2.5, 1.4, 0.8)], 2: [(0, 1.4, 1.0)]}
    for sec in (intro, a1, b1, a2, b2):
        comp(keys, sec, hits, lo=50, hi=69, center=59, v=64, roll=0.025, pedal=True)
    for sec in (a1, b1, a2, b2):
        bassline(bass, sec, 'lofi', lo=31, v=94)
        groove(kit, sec.start, 8, {
            KICK: 'x.....x...x..... x.......x..x....',
            SNARE: '....X.......X... ....X.......X..g',
            HAT: 'x.ox.xo.x.ox.xo. x.ox.xo.x.ox.xoo',
        }, fill={KICK: 'x.....x...x.....', SNARE: '....X.......X.gg', HAT: 'x.o.x.o.x.o.x...', OHAT: '............o...'},
            every=8)
    groove(kit, intro.start, 4, {HAT: '..o...o...o...o.'})
    AM = (' r:.5 G4:.5 Bb4:.5 C5:.5 Eb5:1.5 D5:.5   C5:1 G4:1 Bb4:.75 C5:.25 Eb5:1 '
          ' Ab4:.5 C5:.5 Eb5:.5 G5:.5 F5:2   Eb5:1 D5:.5 B4:.5 Ab4:1.5 r:.5 '
          ' r:.5 Eb5:.5 G5:.5 Bb5:.5 C6:1 Bb5:1   G5:1.5 Eb5:.5 C5:1 Bb4:1 '
          ' Ab4:.5 Bb4:.5 C5:.5 Eb5:.5 G5:1 Ab5:1   G5:.75 F5:.25 Eb5:.5 Db5:.5 B4:2')
    BM = (' r:.5 Bb4:.5 D5:.5 F5:.5 G5:2   F5:1 Ab5:.5 F5:.5 D5:.5 B4:.5 Ab4:1 '
          ' G4:1.5 C5:.5 Eb5:1 D5:1   Db5:1 C5:.5 Bb4:.5 G4:1 F4:1 '
          ' r:.5 Eb5:.5 G5:.5 Bb5:.5 C6:2   Bb5:1 Ab5:.5 G5:.5 F5:1 C5:1 '
          ' F5:1 D5:.5 F5:.5 Ab5:1 C6:1   B5:1 Ab5:.5 F5:.5 Eb5:1 Db5:.5 B4:.5')
    mel(lead, a1, AM, v=76)
    mel(lead, b1, BM, v=76)
    mel(lead, a2, AM, v=72, transpose=12)
    mel(lead, b2, BM, v=74)
    return Track('night_owl', 'Night Owl', 'Jazz piano beats', Clock(82, 0.62, 0.25), s.t,
                 [keys, lead, bass, kit], texture=vinyl, texture_db=-25, wow=0.8, lofi=0.5, seed=111)


# ----------------------------------------------------------------------
# Velvet Room: neo-soul keys and tenor sax


def velvet_room():
    s = Song()
    A = 'Ebmaj9 | Gm7 C7b9 | Fm9 | Abm9 Db13'
    B = 'Abmaj9 | G7#9 | Cm9 | Bbm9 Eb13 | Abmaj9 | Gm7 | Fm9 | Bb13sus'
    intro = s.sec(A)
    a1 = s.sec(A, 2)
    b1 = s.sec(B)
    a2 = s.sec(A, 2)
    brk = s.sec(A)

    keys = ep('ep', level=-1, pan=-0.05, rev=0.3, duck=0.2, opts={'bright': 0.8, 'trem': (4.0, 0.3)},
              fx=[Chorus(0.5, 0.2, 7, 0.25, 0.4), LowpassFilter(7000)])
    lead = ep('lead', level=-2, pan=0.08, rev=0.32, opts={'bright': 1.0}, fx=[LowpassFilter(8000)])
    sax = Part('sax', SAX, level=1, pan=0.1, rev=0.34, vibrato=True, jitter=0.01,
               fx=[HighpassFilter(120), PeakFilter(2800, -2, 1.0), LowpassFilter(9000)])
    pad = Part('pad', 'pad', level=-13, rev=0.5, duck=0.3, opts={'warm': 0.5, 'attack': 1.8})
    bass = Part('bass', 'sub', level=-6, opts={'pluck': 0.35})
    kit = dusty_kit(level=-3, dark=6500, snare_decay=0.16, kick_hz=46, kick_decay=0.32, hat_decay=0.028)
    hits = {4: [(0, 1.9, 1.0), (2, 1.9, 0.78)], 2: [(0, 1.9, 1.0)]}
    for sec in (intro, a1, b1, a2, brk):
        comp(keys, sec, hits, lo=51, hi=72, center=61, v=72, roll=0.02)
    comp(pad, b1, {4: [(0, 4, 1)], 2: [(0, 2, 1)]}, lo=55, hi=77, center=66, v=68)
    for sec in (a1, b1, a2):
        bassline(bass, sec, 'lofi', lo=31, v=94)
        groove(kit, sec.start, 8, {
            KICK: 'x.......x.x..... x......x..x.....',
            SNARE: '....X.......X... ....X.......X...',
            RIM: '..............g. .......g........',
            HAT: 'x.x.x.x.x.x.x.x. x.x.x.x.x.x.xxx.',
        }, fill={KICK: 'x.......x.x.....', SNARE: '....X.......X.gg', HAT: 'x.x.x.x.x.x.....', OHAT: '............o...'},
            every=8)
    bassline(bass, brk, 'hold', lo=31, v=72)
    AM = (' r:.5 Bb3:.5 Eb4:.5 F4:.5 G4:1.5 Bb4:.5   A4:1 G4:.5 F4:.5 E4:1 Db4:1 '
          ' C4:.5 Eb4:.5 G4:.5 Ab4:.5 G4:2   B3:1 Bb3:.5 Ab3:.5 F3:1.5 r:.5 '
          ' r:.5 G4:.5 Bb4:.5 D5:.5 C5:1.5 Bb4:.5   A4:.5 Bb4:.5 A4:.5 G4:.5 E4:1 G4:1 '
          ' Ab4:1.5 G4:.5 F4:1 C4:1   Eb4:1 Db4:.5 B3:.5 Bb3:2')
    BM = (' r:.5 Eb4:.5 G4:.5 Bb4:.5 C5:2   Bb4:1 B4:.5 G4:.5 F4:1 D4:1 '
          ' Eb4:1.5 D4:.5 C4:1 G3:1   Ab3:.5 Bb3:.5 Db4:.5 F4:.5 G4:1 F4:1 '
          ' Eb4:.5 G4:.5 Bb4:.5 C5:.5 Bb4:2   G4:1 F4:.5 D4:.5 Bb3:1.5 r:.5 '
          ' r:.5 C4:.5 Eb4:.5 G4:.5 Ab4:1 G4:1   F4:1.5 Eb4:.5 C4:2')
    mel(sax, a1, AM, v=80)
    mel(sax, b1, BM, v=80)
    mel(lead, a2, AM, v=74, transpose=12)
    return Track('velvet_room', 'Velvet Room', 'Neo-soul keys and sax', Clock(72, 0.62, 0.25), s.t,
                 [keys, lead, sax, pad, bass, kit], texture=vinyl, texture_db=-30, hall=2.6, wow=0.5, lofi=0.3, seed=121)


# ----------------------------------------------------------------------
# Blue Felt: a jazz waltz, vibes and piano


def blue_felt():
    s = Song(meter=3)
    intro = s.sec('Dm9 | Gm9 | Em7b5 | A7alt')
    A = ('Dm9 | Dm9 | Gm9 | Gm9 | Em7b5 | A7b9 | Dm9 | Dm9 | '
         'Bbmaj7 | Bbmaj7 | Em7b5 | A7b9 | Dm9 | G13 | Em7b5 | A7alt')
    B = ('Fmaj9 | Fmaj9 | Bbmaj7#11 | Bbmaj7#11 | Em7b5 | A7b9 | Dm9 | Dm9 | '
         'Gm9 | C13 | Fmaj9 | Bbmaj7 | Em7b5 | A7b9 | Dm9 | A7alt')
    a1 = s.sec(A)
    b1 = s.sec(B)
    a2 = s.sec(A)
    b2 = s.sec(B)

    piano = Part('piano', SALAMANDER, level=-3, width=0.7, pan=-0.12, rev=0.24, fx=[LowpassFilter(9000)])
    vibes = Part('vibes', GM_VIBES, level=0, pan=0.15, rev=0.32, fx=[LowpassFilter(8500)])
    solo = Part('solo', SALAMANDER, level=-1, width=0.6, pan=-0.04, rev=0.26, fx=[LowpassFilter(9000)])
    bass = Part('bass', GM_BASS, level=-3, rev=0.06, fx=[LowpassFilter(2400), LowShelfFilter(120, 2)])
    ride = ride_kit(level=-16)
    brush = brush_kit()
    kit = soft_kit(level=-9, dark=5500, kick_hz=52, kick_decay=0.25)
    for sec in (intro, a1, b1, a2, b2):
        comp(piano, sec, {3: [(0, 1.2, 0.9), (1.5, 1.4, 0.72)]}, lo=50, hi=68, center=58, v=58, roll=0.012)
        bassline(bass, sec, 'waltz', lo=28, v=88)
    for sec in (a1, b1, a2, b2):
        brushes(brush, sec, 'waltz', meter=3)
        groove(ride, sec.start, 16, {SRIDE: 'g...........'}, meter=3)
        groove(kit, sec.start, 16, {KICK: 'g...........', STICK: '............ ........g...'}, meter=3)
    brushes(brush, intro, 'waltz', meter=3, v=0.7)
    AM = (' A4:1 D5:1 E5:1   F5:2 E5:1   D5:1 Bb4:1 A4:1   G4:3 '
          ' G4:1 Bb4:1 D5:1   C#5:2 Bb4:1   A4:1 E5:1 F5:1   D5:3 '
          ' F5:1 D5:1 A4:1   C5:2 D5:1   Bb4:1 G4:1 E4:1   F4:1 G4:1 Bb4:1 '
          ' A4:1.5 C5:.5 E5:1   F5:1 E5:1 B4:1   D5:1 C5:1 Bb4:1   C#5:3')
    BM = (' C5:1 E5:1 G5:1   A5:2 G5:1   F5:1 E5:1 D5:1   A4:3 '
          ' G4:1 Bb4:1 D5:1   F5:1.5 E5:.5 C#5:1   D5:1 A4:1 C5:1   E5:3 '
          ' F5:1 D5:1 Bb4:1   A4:1 G4:1 E4:1   F4:1 A4:1 C5:1   D5:2 F5:1 '
          ' E5:1 D5:1 Bb4:1   G4:1 Bb4:1 C#5:1   D5:3   r:1 F4:1 G4:1')
    mel(vibes, a1, AM, v=82)
    mel(vibes, b1, BM, v=82)
    mel(solo, a2, AM, v=72, transpose=12)
    mel(vibes, b2, BM, v=78)
    return Track('blue_felt', 'Blue Felt', 'Jazz waltz', Clock(112, 0.62, 0.5), s.t,
                 [piano, vibes, solo, bass, brush, ride, kit], hall=2.4, wow=0.2, lofi=0.1, seed=131, meter=3)


# ----------------------------------------------------------------------
# Second Hand: bossa nova with a tenor sax


def second_hand():
    s = Song()
    intro = s.sec('Am9 | Bm7b5 E7b9 | Am9 | Bm7b5 E7b9')
    A = 'Am9 | Bm7b5 E7b9 | Am9 | Gm9 C13 | Fmaj9 | Bb13 | Em7 | Bm7b5 E7b9'
    B = 'Dm9 | G13 | Cmaj9 | Fmaj7#11 | Bm7b5 | E7b9 | Am9 | Bm7b5 E7b9'
    a1 = s.sec(A)
    a2 = s.sec(A)
    b1 = s.sec(B)
    a3 = s.sec(A)
    b2 = s.sec(B)

    gtr = Part('guitar', NYLON, level=-1, pan=-0.14, rev=0.2, room=0.15, jitter=0.007,
               fx=[HighpassFilter(70), PeakFilter(250, -2, 1)])
    sax = Part('sax', SAX, level=1, pan=0.1, rev=0.3, vibrato=True, jitter=0.01,
               fx=[HighpassFilter(120), PeakFilter(2800, -2, 1.0), LowpassFilter(9000)])
    vibes = Part('vibes', GM_VIBES, level=-1, pan=0.16, rev=0.3, fx=[LowpassFilter(8000)])
    pad = Part('pad', 'pad', level=-15, rev=0.5, opts={'warm': 0.5, 'attack': 2.0})
    bass = Part('bass', GM_BASS, level=-5, rev=0.06, fx=[LowpassFilter(1800)])
    perc = Part('perc', 'drums', level=-9, rev=0.1, room=0.3, jitter=0.004, fx=[LowpassFilter(9500)],
                opts={'kick_hz': 55, 'kick_decay': 0.2})
    bossa_guitar(gtr, (intro, a1, a2, b1, a3, b2))
    for sec in (b1, b2):
        comp(pad, sec, {4: [(0, 4, 1)], 2: [(0, 2, 1)]}, lo=55, hi=76, center=65, v=64)
    for sec in (a1, a2, b1, a3, b2):
        bassline(bass, sec, 'bossa', lo=28, v=86)
        groove(perc, sec.start, 8, {
            SHAKER: 'x.oox.oox.oox.oo',
            STICK: '..x..x....x...x. ..x...x...x.....',
            KICK: 'o.....g.o.....g.',
        })
    A1 = (' E4:1.5 G4:.5 B4:1 C5:1   D5:1 A4:1 G#4:1.5 F4:.5   E4:3 r:1 '
          ' r:.5 D4:.5 F4:.5 A4:.5 Bb4:1 A4:1   G4:1.5 A4:.5 C5:1 E5:1 '
          ' D5:1.5 C5:.5 Ab4:1 G4:1   B4:1.5 G4:.5 E4:1 F#4:1   A4:1 D4:1 G#4:2')
    A2 = (' E5:1.5 D5:.5 C5:1 B4:1   A4:1.5 F4:.5 G#4:1 B4:1   C5:3 r:1 '
          ' r:.5 Bb4:.5 A4:.5 G4:.5 E4:1 G4:1   A4:1.5 G4:.5 A4:1 C5:1 '
          ' Bb4:1.5 Ab4:.5 F4:1 D4:1   E4:1.5 F#4:.5 G4:1 B4:1   D5:1 C5:.5 B4:.5 G#4:2')
    BM = (' F4:1.5 A4:.5 C5:1 E4:1   D4:1.5 E4:.5 F4:1 B3:1   E4:1.5 G4:.5 B4:1 D5:1 '
          ' C5:1.5 B4:.5 A4:1 E4:1   D4:1 F4:1 A4:1.5 G4:.5   F4:1.5 E4:.5 D4:1 G#3:1 '
          ' A3:.5 C4:.5 E4:.5 G4:.5 B4:2   A4:1 F4:1 E4:1 G#4:1')
    mel(sax, a1, A1, v=80)
    mel(sax, a2, A2, v=80)
    mel(sax, b1, BM, v=80)
    mel(vibes, a3, A1, v=80, transpose=12)
    mel(sax, b2, BM, v=78)
    return Track('second_hand', 'Second Hand', 'Bossa nova sax', Clock(108, 0.5, 0.5), s.t,
                 [gtr, sax, vibes, pad, bass, perc], hall=2.3, wow=0.2, seed=141)


# ----------------------------------------------------------------------
# Pocket Aces: chillhop with a nylon guitar lead


def pocket_aces():
    s = Song()
    intro = s.sec('Cmaj9 | Bm7 | Am9 | D13')
    A = 'Cmaj9 | Bm7 | Am9 | D13 | Gmaj9 | Em9 | Am9 | D9sus'
    B = 'Em9 | A13 | Dmaj9 | Gmaj7 | Cmaj9 | Bm7 E7b9 | Am9 | D13sus D7b9'
    a1 = s.sec(A)
    b1 = s.sec(B)
    a2 = s.sec(A)
    b2 = s.sec(B)

    keys = ep('ep', level=-2, pan=-0.08, rev=0.25, duck=0.3, opts={'bright': 0.9, 'trem': (4.5, 0.2)},
              fx=[Chorus(0.7, 0.2, 7, 0.2, 0.4), LowpassFilter(7500)])
    gtr = Part('guitar', NYLON, level=0, pan=0.12, rev=0.22, room=0.12, jitter=0.006,
               fx=[HighpassFilter(90), PeakFilter(250, -2, 1)])
    vibes = Part('vibes', GM_VIBES, level=-1, pan=0.15, rev=0.28, fx=[LowpassFilter(8500)])
    bass = Part('bass', 'sub', level=-5, opts={'pluck': 0.22})
    kit = dusty_kit(level=-1, dark=8000, snare_decay=0.12, hat_decay=0.03)
    hits = {4: [(0, 1.4, 1.0), (1.75, 0.5, 0.65), (2.5, 1.4, 0.85)], 2: [(0, 1.2, 1.0), (1.5, 0.45, 0.7)]}
    for sec in (intro, a1, b1, a2, b2):
        comp(keys, sec, hits, lo=51, hi=72, center=61, v=72, roll=0.01)
    for sec in (a1, b1, a2, b2):
        bassline(bass, sec, 'lofi', lo=31, v=96)
        groove(kit, sec.start, 8, {
            KICK: 'x.....x...x..... x.....x..x.x....',
            SNARE: '....X.......X... ....X.......X..g',
            SNAP: '....o.......o...',
            HAT: 'x.ox.xo.x.ox.xo. x.ox.xo.x.ox.xoo',
        }, fill={KICK: 'x.....x...x.....', SNARE: '....X.......X.gg', HAT: 'x.o.x.o.x.o.x...', OHAT: '............o...'},
            every=8)
    groove(kit, intro.start, 4, {HAT: '..o...o...o...o.', SNAP: '....o.......o...'})
    AM = (' r:.5 G4:.5 B4:.5 D5:.5 E5:1 D5:1   B4:1.5 A4:.5 F#4:1 D4:1   r:.5 E4:.5 G4:.5 B4:.5 C5:1 B4:1 '
          ' A4:1.5 F#4:.5 E4:1 C4:1   D4:.5 G4:.5 A4:.5 B4:.5 D5:2   B4:1 G4:.5 F#4:.5 E4:1 G4:1 '
          ' A4:1.5 B4:.5 C5:1 E5:1   D5:1.5 C5:.5 A4:2')
    BM = (' r:.5 B4:.5 D5:.5 F#5:.5 G5:1 F#5:1   E5:1.5 C#5:.5 B4:1 G4:1   F#4:1.5 A4:.5 C#5:1 E5:1 '
          ' D5:1.5 B4:.5 F#4:2   E4:.5 G4:.5 B4:.5 D5:.5 E5:2   D5:1 A4:1 G#4:1 F4:1 '
          ' E4:1.5 G4:.5 A4:1 C5:1   B4:1 A4:1 F#4:1 Eb4:1')
    mel(gtr, a1, AM, v=84)
    mel(gtr, b1, BM, v=84)
    mel(vibes, a2, AM, v=80, transpose=12)
    mel(gtr, b2, BM, v=82)
    return Track('pocket_aces', 'Pocket Aces', 'Chillhop guitar', Clock(90, 0.6, 0.25), s.t,
                 [keys, gtr, vibes, bass, kit], texture=vinyl, texture_db=-27, wow=0.6, lofi=0.4, seed=151)


# ----------------------------------------------------------------------
# City Lights: lo-fi piano and keys after dark


def city_lights():
    s = Song()
    A = 'Dbmaj9 | C7#9 | Fm9 | Ebm9 Ab13'
    B = 'Bbm9 | Eb13 | Abmaj9 | Fm9 | Dbmaj9 | Gm7b5 C7b9 | Fm9 | Eb13sus'
    intro = s.sec(A)
    a1 = s.sec(A, 2)
    b1 = s.sec(B)
    a2 = s.sec(A, 2)
    b2 = s.sec(B)

    piano = Part('piano', SALAMANDER, level=-1, width=0.7, pan=-0.06, rev=0.24, duck=0.25,
                 fx=[LowpassFilter(5500), LowShelfFilter(200, -3)])
    lead = ep('lead', level=-1, pan=0.06, rev=0.3, opts={'bright': 0.8, 'trem': (5.0, 0.15)}, fx=[LowpassFilter(6500)])
    vibes = Part('vibes', GM_VIBES, level=-10, pan=0.18, rev=0.35, fx=[LowpassFilter(7000)])
    solo = Part('solo', SALAMANDER, level=0, width=0.6, pan=0.04, rev=0.28, fx=[LowpassFilter(7500)])
    pad = Part('pad', 'pad', level=-12, rev=0.5, duck=0.35, opts={'warm': 0.45, 'attack': 1.6})
    bass = Part('bass', 'sub', level=-7, opts={'pluck': 0.3})
    kit = dusty_kit(level=-2, dark=6500, kick_decay=0.3)
    hits = {4: [(0, 2.6, 1.0), (2.75, 1.2, 0.7)], 2: [(0, 1.8, 1.0)]}
    for sec in (intro, a1, b1, a2, b2):
        comp(piano, sec, hits, lo=47, hi=66, center=56, v=66, roll=0.03, pedal=True)
    for sec in (b1, b2):
        comp(pad, sec, {4: [(0, 4, 1)], 2: [(0, 2, 1)]}, lo=55, hi=76, center=66, v=68)
    for sec in (a1, b1, a2, b2):
        bassline(bass, sec, 'lofi', lo=31)
        groove(kit, sec.start, 8, {
            KICK: 'x......o..x..... x.o.......x....o',
            SNARE: '....X.......X..g ....X.......X...',
            HAT: 'x.o.x.ogx.o.x.o. x.o.x.o.x.ogx.o.',
        }, fill={KICK: 'x......o..x.....', SNARE: '....X.......X.gg', HAT: 'x.o.x.o.x.o.o.o.', OHAT: '..............o.'},
            every=8)
    groove(kit, intro.start, 4, {HAT: '..o...o...o...o.'})
    AM = (' r:.5 Ab4:.5 C5:.5 Eb5:.5 F5:1.5 Eb5:.5   E5:1 Eb5:.5 C5:.5 Bb4:1 G4:1 '
          ' Ab4:1.5 G4:.5 F4:1 C5:1   Gb4:1 F4:.5 Eb4:.5 C4:1 Eb4:1 '
          ' r:.5 F4:.5 Ab4:.5 C5:.5 Eb5:1 C5:1   Bb4:1.5 G4:.5 E4:1 Db4:1 '
          ' C4:.5 Eb4:.5 F4:.5 G4:.5 Ab4:2   Bb4:1 Gb4:1 F4:2')
    BM = (' r:.5 F4:.5 Ab4:.5 C5:.5 Db5:1.5 C5:.5   Bb4:1 G4:1 F4:1 Db4:1 '
          ' Eb4:.5 G4:.5 Bb4:.5 C5:.5 Eb5:2   Eb5:1 C5:.5 Ab4:.5 G4:1 F4:1 '
          ' Ab4:1.5 C5:.5 Eb5:1 F5:1   F5:1 Db5:.5 Bb4:.5 E4:1 G4:1 '
          ' Ab4:1.5 G4:.5 F4:1 Eb4:1   F4:2 r:2')
    mel(lead, a1, AM, v=78)
    mel(vibes, a1, AM, v=70, transpose=12, check=False)
    mel(lead, b1, BM, v=78)
    mel(vibes, b1, BM, v=70, transpose=12, check=False)
    mel(solo, a2, AM, v=74)
    mel(lead, b2, BM, v=76)
    return Track('city_lights', 'City Lights', 'Lo-fi keys after dark', Clock(78, 0.6, 0.25), s.t,
                 [piano, lead, vibes, solo, pad, bass, kit], texture=vinyl, texture_db=-25, wow=0.9, lofi=0.55, seed=161)


# ----------------------------------------------------------------------
# Soft Shuffle: piano and nylon guitar on a slow shuffle


def soft_shuffle():
    s = Song()
    intro = s.sec('Em9 | Cmaj7#11 | Am9 | B7b9')
    A = 'Em9 | Cmaj7#11 | Am9 | B7b9 | Em9 | Cmaj7#11 | F#m7b5 | B7alt'
    B = 'Am9 | D13 | Gmaj9 | Cmaj9 | F#m7b5 | B7b9 | Em9 | F#m7b5 B7b9'
    a1 = s.sec(A)
    b1 = s.sec(B)
    a2 = s.sec(A)
    b2 = s.sec(B)

    piano = Part('piano', UPRIGHT, level=0, pan=0.1, rev=0.28, jitter=0.01, fx=[LowpassFilter(8500)])
    gtr = Part('guitar', NYLON, level=-2, pan=-0.16, rev=0.2, room=0.15, jitter=0.008, fx=[HighpassFilter(80)])
    glead = Part('gtr lead', NYLON, level=0, pan=-0.08, rev=0.24, jitter=0.006, fx=[HighpassFilter(90)])
    keys = Part('keys', UPRIGHT, level=-4, pan=0.12, rev=0.28, fx=[LowpassFilter(7000)])
    bass = Part('bass', GM_BASS, level=-4, rev=0.06, fx=[LowpassFilter(2000), LowShelfFilter(100, 2)])
    kit = soft_kit(level=-10, kick_hz=50, kick_decay=0.3, hat_decay=0.035)
    brush = brush_kit()
    pattern = [(0, 'b'), (1, 1), (1.5, 2), (2, 'f'), (3, 1), (3.5, 3)]
    for sec in (intro, a1, a2, b2):
        arp(gtr, sec, pattern, lo=52, hi=71, center=61, v=64, bass_lo=40, ring=0.9)
    comp(keys, b1, {4: [(0, 1.4, 0.9), (2.5, 1.4, 0.8)], 2: [(0, 1.4, 0.9)]}, lo=50, hi=68, center=58, v=58, roll=0.03,
         pedal=True)
    for sec in (a1, b1, a2, b2):
        bassline(bass, sec, 'two', lo=28, v=88)
        brushes(brush, sec)
        groove(kit, sec.start, 8, {KICK: 'o.......g....... o.........g.....'})
    AM = (' r:.5 B4:.5 D5:.5 F#5:.5 G5:1.5 F#5:.5   E5:1 B4:.5 G4:.5 F#4:2   r:.5 E4:.5 G4:.5 B4:.5 C5:1 E5:1 '
          ' D#5:1.5 C5:.5 A4:1 F#4:1   G4:.5 B4:.5 D5:.5 E5:.5 F#5:2   G5:1.5 F#5:.5 E5:1 B4:1 '
          ' A4:1 C5:1 E5:1.5 D5:.5   D#5:1 C5:1 A4:.5 F4:.5 G4:1')
    BM = (' r:.5 C5:.5 E5:.5 G5:.5 B5:1.5 A5:.5   F#5:1 E5:.5 C5:.5 B4:2   D5:1.5 F#5:.5 A5:1 G5:1 '
          ' E5:1.5 D5:.5 B4:2   A4:1 C5:1 E5:1 D5:1   D#5:1.5 C5:.5 B4:1 A4:1 '
          ' G4:1.5 F#4:.5 E4:1 B4:1   A4:1 C5:1 D#5:1 F#5:1')
    mel(piano, a1, AM, v=74)
    mel(glead, b1, BM, v=80, transpose=-12)
    mel(piano, a2, AM, v=70, transpose=12)
    mel(piano, b2, BM, v=72)
    return Track('soft_shuffle', 'Soft Shuffle', 'Piano and guitar, slow swing', Clock(70, 0.66, 0.5), s.t,
                 [piano, gtr, glead, keys, bass, brush, kit], texture=vinyl, texture_db=-32, hall=2.6, wow=0.3,
                 lofi=0.15, seed=171)


# ----------------------------------------------------------------------
# Penthouse: a neo-soul groove in F minor


def penthouse():
    s = Song()
    intro = s.sec('Fm9 | Bb13 | Fm9 | Bb13')
    A = 'Fm9 | Bb13 | Fm9 | Bb13 | Dbmaj9 | C7#9 | Fm9 | Gm7b5 C7b9'
    B = 'Ebmaj9 | Dbmaj9 | Cm9 | Fm9 | Bbm9 | Eb13 | Abmaj9 | Gm7b5 C7alt'
    a1 = s.sec(A)
    b1 = s.sec(B)
    a2 = s.sec(A)
    b2 = s.sec(B)

    keys = ep('ep', level=-1, pan=-0.08, rev=0.26, duck=0.25, opts={'bright': 1.0, 'trem': (5.5, 0.25)},
              fx=[Chorus(0.8, 0.25, 7, 0.25, 0.45), LowpassFilter(7500)])
    vibes = Part('vibes', GM_VIBES, level=-1, pan=0.15, rev=0.28, fx=[LowpassFilter(8500)])
    solo = Part('solo', SALAMANDER, level=-1, width=0.6, pan=0.05, rev=0.25, fx=[LowpassFilter(8000)])
    pad = Part('pad', 'pad', level=-14, rev=0.5, duck=0.35, opts={'warm': 0.5, 'attack': 1.5})
    bass = Part('bass', 'sub', level=-4, opts={'pluck': 0.15})
    kit = dusty_kit(level=-1, dark=8000, snare_decay=0.11, hat_decay=0.026)
    hits = {4: [(0, 0.7, 1.0), (0.75, 0.5, 0.6), (1.5, 1.0, 0.85), (3, 0.8, 0.7)], 2: [(0, 0.7, 1.0), (0.75, 1.0, 0.7)]}
    for sec in (intro, a1, b1, a2, b2):
        comp(keys, sec, hits, lo=51, hi=72, center=61, v=74, roll=0.008)
    for sec in (b1, b2):
        comp(pad, sec, {4: [(0, 4, 1)], 2: [(0, 2, 1)]}, lo=55, hi=77, center=66, v=66)
    for sec in (a1, b1, a2, b2):
        for b, d, c in sec.chords:
            r = lowest(c.bass, 29)
            if d >= 4:
                for off, dur, p, v in ((0, 0.6, r, 98), (0.75, 0.4, r, 70), (1.5, 0.9, r + 12, 66),
                                       (2.5, 0.5, r, 88), (3.25, 0.5, r + 7, 64)):
                    bass.add(b + off, dur, p, v)
            else:
                bass.add(b, 0.6, r, 96)
                bass.add(b + 0.75, 0.9, r + 7, 70)
        groove(kit, sec.start, 8, {
            KICK: 'x..x......x..... x..x.....x.x....',
            SNARE: '....X.......X... ....X.......X...',
            SNAP: '....o.......o...',
            HAT: 'x.xxx.x.x.xxx.x. x.xxx.x.x.xxx.xx',
        }, fill={KICK: 'x..x......x.....', SNARE: '....X.......X.gg', HAT: 'x.xxx.x.x.x.....', OHAT: '............o...'},
            every=8)
    groove(kit, intro.start, 4, {HAT: 'x.xxx.x.x.xxx.x.', SNAP: '....o.......o...'})
    AM = (' r:.5 C5:.5 Eb5:.5 F5:.5 G5:1 Ab5:1   G5:1.5 F5:.5 D5:1 C5:1   r:.5 Ab4:.5 C5:.5 Eb5:.5 F5:1.5 Eb5:.5 '
          ' D5:1 C5:.5 Bb4:.5 G4:2   Ab4:.5 C5:.5 Eb5:.5 F5:.5 Ab5:2   G5:1 Eb5:1 E5:1 C5:1 '
          ' Ab5:1.5 G5:.5 F5:1 C5:1   Db5:1 Bb4:1 E4:1 G4:1')
    BM = (' r:.5 G4:.5 Bb4:.5 D5:.5 F5:2   Eb5:1.5 C5:.5 Ab4:2   G4:.5 Bb4:.5 D5:.5 Eb5:.5 G5:2 '
          ' F5:1 Eb5:.5 C5:.5 Ab4:2   Db5:1.5 C5:.5 Bb4:1 F4:1   G4:1 Bb4:1 C5:1 Db5:1 '
          ' C5:1.5 Eb5:.5 G5:2   F5:1 Db5:1 E5:1 Ab4:1')
    mel(vibes, a1, AM, v=82)
    mel(vibes, b1, BM, v=82)
    mel(solo, a2, AM, v=74)
    mel(vibes, b2, BM, v=80)
    return Track('penthouse', 'Penthouse', 'Neo-soul groove', Clock(88, 0.58, 0.25), s.t,
                 [keys, vibes, solo, pad, bass, kit], texture=vinyl, texture_db=-30, wow=0.5, lofi=0.3, seed=181)


KEPT = [late_deal, nylon_sunday, ghost_light, small_blind, riverboat, golden_hour]
ROUND2 = [smoke_rings, cool_hand, night_owl, velvet_room, blue_felt, second_hand, pocket_aces, city_lights,
          soft_shuffle, penthouse]
ALL = KEPT + ROUND2


def _brush_test(name, title, blurb, sweeps, taps=True, sticks=False):
    """Eight bars of a slow swing with bass and piano, to judge one way of
    playing the kit in a mix."""
    s = Song()
    a = s.sec('Dm9 | G13 | Cmaj9 | A7b9 | Dm9 | G13 | Cmaj9 | Cmaj9')
    piano = Part('piano', SALAMANDER, level=-3, width=0.7, pan=-0.1, rev=0.25, fx=[LowpassFilter(8000)])
    bass = Part('bass', GM_BASS, level=-3, rev=0.06, fx=[LowpassFilter(2400), LowShelfFilter(120, 2)])
    comp(piano, a, {4: [(0, 1.4, 0.9), (2.5, 1.2, 0.8)], 2: [(0, 1.4, 0.9)]}, lo=50, hi=68, center=58, v=58, roll=0.012)
    bassline(bass, a, 'walk', lo=28, v=88)
    parts = [piano, bass]
    if sticks:
        ride = ride_kit(level=-12)
        kit = soft_kit(level=-9, dark=5500, kick_hz=52, kick_decay=0.25)
        groove(ride, a.start, 8, {SRIDE: 'g.....o.g.....o.g.....o.g.....o.'})
        groove(kit, a.start, 8, {KICK: 'g.......g.......', HAT: '....o.......o...', STICK: '............g...'})
        parts += [ride, kit]
    else:
        kit = brush_kit(level=-8, dark=3400 if sweeps else 5200, **sweeps)
        bars = 8
        for bar in range(bars):
            b = a.start + bar * 4
            if sweeps:
                for k in range(4):
                    kit.add(b + k, 0.9, BSWEEP, 64 if k % 2 == 0 else 72)
            if taps:
                for off, vel in ((1, 62), (1.5, 40), (3, 62), (3.5, 40)):
                    kit.add(b + off, 0.25, BTAP, vel)
            for k in (1, 3):
                kit.add(b + k, 0.2, FHAT, 40)
        parts.append(kit)
    return Track(name, title, blurb, Clock(92, 0.64, 0.5), s.t, parts, hall=2.0, seed=7)


def brush_a():
    return _brush_test('brush_a', 'A: taps only', 'Brush taps and foot hat, no sweeps', {})


def brush_b():
    return _brush_test('brush_b', 'B: soft sweeps', 'Quiet, dark sweeps that breathe, plus taps',
                       {'skin_only': True, 'pulse': True, 'sweep_gain': 0.45})


def brush_c():
    return _brush_test('brush_c', 'C: no brushes', 'Ride cymbal and cross-stick instead', {}, sticks=True)


ALL += [brush_a, brush_b, brush_c]
