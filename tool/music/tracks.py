"""Duel's store tracks, written out note by note. Each function returns a
Track for engine.render. Chords are voiced and voice-led by the engine;
melodies, bass lines, comping and grooves are written here."""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np
from pedalboard import Bitcrush, Chorus, Compressor, HighpassFilter, HighShelfFilter, LowpassFilter, LowShelfFilter, PeakFilter

from engine import (
    BRUSH_SLAP,
    BRUSH_SWIRL,
    BRUSH_TAP,
    CONGA,
    GM_BASS,
    GM_BRUSH,
    GM_CELESTA,
    GM_FRETLESS,
    GM_KALIMBA,
    GM_MUSICBOX,
    GM_VIBES,
    HAT,
    JAZZ_KICK,
    KICK,
    NYLON,
    OHAT,
    RIDE,
    RIM,
    SALAMANDER,
    SAX,
    SHAKER,
    SNAP,
    SWIRL,
    SNARE,
    UPRIGHT,
    Clock,
    Part,
    Track,
    at,
    beats_of,
    bubbles,
    lowest,
    melody,
    prog_in,
    rain,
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
# 2. Smoke Rings: a slow tenor ballad


def smoke_rings():
    s = Song()
    intro = s.sec('Gm9 | C13 | Fmaj9 | Gm9 C7b9')
    A = 'Fmaj9 | Bb13 | Am7 | D7b9 | Gm9 | C13 | Fmaj9 Dm9 | Gm9 C7b9'
    B = 'Bbmaj9 | Bbm9 Eb13 | Am7 | Abdim7 | Gm9 | C13sus C7b9 | Fmaj9 | Gm9 C7b9'
    a1 = s.sec(A)
    b1 = s.sec(B)
    a2 = s.sec(A)
    b2 = s.sec(B)

    piano = Part('piano', SALAMANDER, level=-2, width=0.7, pan=-0.1, rev=0.3, fx=[LowpassFilter(9000)])
    sax = Part('sax', SAX, level=1, pan=0.08, rev=0.35, vibrato=True, jitter=0.01,
               fx=[HighpassFilter(120), PeakFilter(2800, -2, 1.0), LowpassFilter(9000)])
    lead = Part('lead', SALAMANDER, level=-1, width=0.6, pan=0.05, rev=0.32)
    bass = Part('bass', GM_BASS, level=-3, pan=0.05, rev=0.08, fx=[LowpassFilter(2500), LowShelfFilter(120, 2)])
    kit = Part('brush', GM_BRUSH, level=-8, pan=0.0, rev=0.15, room=0.2, jitter=0.008, fx=[LowpassFilter(7000)])
    sw = Part('swirl', 'drums', level=-12, pan=-0.1, rev=0.15, room=0.2, jitter=0.01, opts={'swirl_len': 0.9})
    hits = {4: [(0, 2.9, 1.0), (2.5, 1.4, 0.62)], 2: [(0, 1.9, 1.0)]}
    for sec in (intro, a1, b1, a2, b2):
        comp(piano, sec, hits, lo=50, hi=69, center=59, v=60, roll=0.04, pedal=True)
    for sec in (a1, b1, a2):
        bassline(bass, sec, 'two', lo=28)
    bassline(bass, b2, 'walk', lo=28)
    for sec in (a1, b1, a2, b2):
        groove(kit, sec.start, 8, {BRUSH_TAP: '....x.g.....x.g.', JAZZ_KICK: 'g...............'})
        groove(sw, sec.start, 8, {SWIRL: 'x...o...x...o...'})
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
                 [piano, sax, lead, bass, kit, sw], texture=vinyl, texture_db=-34, hall=2.8, wow=0.3, lofi=0.15, seed=21)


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
    # bossa guitar: thumb on 1 and 3, fingers on the clave
    prev = None
    from engine import voice as _v
    for sec in (intro, a1, a2, b1, a3, b2):
        for b, d, c in sec.chords:
            bar = int(b // 4)
            vc = _v(c.rootless, prev, 52, 70, 61)
            prev = vc
            r = lowest(c.bass, 40)
            f = r + 7 if r + 7 < 52 else r - 5
            if d >= 4:
                gtr.add(b, 1.8, r, 82)
                gtr.add(b + 2, 1.8, f, 74)
                offs = [0, 1.5, 3] if bar % 2 == 0 else [1, 2.5]
            else:
                gtr.add(b, d * 0.9, r, 82)
                offs = [0.5] if d >= 2 else [0]
            for o in offs:
                dur = 0.55 if o < 3 else 0.9
                for i, p in enumerate(vc):
                    gtr.add(b + o + i * 0.015, dur, p, 62 + 4 * i)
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
# 5. Rain Check: solo piano in the rain


def rain_check():
    s = Song()
    A = 'Fmaj7 | Em7 | Dm9 | G13sus G13 | Cmaj9 | Am9 | Dm9 | E7b9'
    B = 'Fmaj9 | Fm6 | Em7 | A7b9 | Dm9 | G13 | Cmaj9 | Bm7b5 E7b9'
    a1 = s.sec(A)
    b1 = s.sec(B)
    a2 = s.sec(A)
    b2 = s.sec(B)

    lh = Part('left', UPRIGHT, level=-2, pan=-0.08, rev=0.3, jitter=0.012, fx=[LowpassFilter(8000)])
    rh = Part('right', UPRIGHT, level=0, pan=0.06, rev=0.32, jitter=0.012, fx=[LowpassFilter(9000)])
    for sec in (a1, b1, a2, b2):
        for b, d, c in sec.chords:
            r = lowest(c.bass, 36)
            lh.add(b, d - 0.05, r, 66)
            if d >= 4:
                lh.add(b + 1, 0.9, r + 7, 52)
        comp(lh, sec, {4: [(1.5, 2.4, 1.0)], 2: [(0.5, 1.4, 1.0)]}, lo=52, hi=67, center=59, v=54, roll=0.08, pedal=True)
    A1 = (' E5:1.5 C5:.5 A4:1 C5:1   D5:1.5 B4:.5 G4:1 B4:1   C5:1 E5:1 F5:1.5 E5:.5   D5:2 B4:1 A4:1 '
          ' E5:1.5 D5:.5 E5:1 G5:1   E5:1.5 C5:.5 B4:1 A4:1   F4:1 A4:1 C5:1 E5:1   D5:1.5 C5:.5 B4:1 G#4:1')
    B1 = (' A4:1 C5:1 G5:1.5 E5:.5   F5:1.5 D5:.5 C5:1 Ab4:1   G4:1.5 B4:.5 D5:1 E5:1   C#5:1.5 Bb4:.5 A4:1 G4:1 '
          ' F4:1 A4:1 E5:1.5 D5:.5   B4:1 D5:1 F5:1 E5:1   E5:1.5 G5:.5 D5:2   D5:1 F5:1 E5:1 G#4:1')
    mel(rh, a1, A1, v=70)
    mel(rh, b1, B1, v=70)
    mel(rh, a2, A1, v=66, transpose=12)
    mel(rh, b2, B1, v=68)
    return Track('rain_check', 'Rain Check', 'Piano in the rain', Clock(62, 0.55, 0.5), s.t,
                 [lh, rh], texture=rain, texture_db=-19, hall=3.0, hall_bright=0.8, wow=0.25, seed=51)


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
# 8. Deep End: underwater chill


def deep_end():
    s = Song()
    intro = s.sec('Em9 | A13 | Em9 | A13')
    A = 'Em9 | A13 | Em9 | A13 | Cmaj9 | Bm7 | Am9 | B7sus'
    B = 'Cmaj9 | D6 | Bm7 | Em9 | Am9 | D9 | Gmaj9 | F#m7b5 B7b9'
    a1 = s.sec(A)
    b1 = s.sec(B)
    a2 = s.sec(A)
    b2 = s.sec(B)
    brk = s.sec('Cmaj9 | Bm7 | Am9 | B7sus')

    keys = ep('ep', level=-2, rev=0.45, duck=0.25, opts={'bright': 0.6, 'trem': (2.0, 0.4)},
              fx=[Chorus(0.3, 0.4, 10, 0.3, 0.6), LowpassFilter(4500)])
    pad = Part('pad', 'pad', level=-8, rev=0.7, duck=0.3, opts={'warm': 0.55, 'attack': 2.5, 'release': 3.0},
               fx=[Chorus(0.15, 0.5, 12, 0.2, 0.6)])
    kal = Part('kalimba', GM_KALIMBA, level=-2, pan=0.18, rev=0.5, fx=[LowpassFilter(7000)])
    bass = Part('bass', 'sub', level=-5, opts={'pluck': 0.6})
    kit = Part('drums', 'drums', level=-5, rev=0.2, room=0.25, jitter=0.005,
               fx=[Bitcrush(bit_depth=12), LowpassFilter(5000)], opts={'kick_hz': 46, 'kick_decay': 0.35})
    for sec in (intro, a1, b1, a2, b2, brk):
        comp(keys, sec, {4: [(0, 2.8, 1.0), (3, 1, 0.6)]}, lo=50, hi=70, center=59, v=70, roll=0.02)
        comp(pad, sec, {4: [(0, 4, 1)]}, lo=55, hi=79, center=67, v=72)
    for sec in (a1, b1, a2, b2):
        bassline(bass, sec, 'float', lo=28, v=90)
        groove(kit, sec.start, 8, {
            KICK: 'x.......o.x..... x.........x.....',
            RIM: '....o.......o...',
            SHAKER: 'g.o.g.o.g.o.g.og',
        })
    bassline(bass, brk, 'hold', lo=28, v=70)
    BM = (' r:.5 G5:.5 B5:.5 D6:.5 E6:1 D6:1   r:.5 F#5:.5 A5:.5 B5:.5 D6:2   B5:.75 A5:.25 F#5:1 D5:2 '
          ' r:.5 E5:.5 G5:.5 B5:.5 F#5:2   r:.5 C6:.5 B5:.5 A5:.5 E5:1 G5:1   F#5:1.5 E5:.5 D5:2 '
          ' r:.5 B5:.5 A5:.5 F#5:.5 D5:1 B4:1   A5:1 C6:1 B5:1 D#5:1')
    AM = (' r:1 B5:.5 A5:.5 G5:1 F#5:1   E5:1.5 F#5:.5 A5:2   r:1 B5:.5 D6:.5 B5:1 G5:1   F#5:1.5 E5:.5 C#5:2 '
          ' r:.5 E5:.5 G5:.5 B5:.5 D6:1 B5:1   A5:1.5 F#5:.5 D5:2   r:.5 E5:.5 G5:.5 A5:.5 C6:1 B5:1 '
          ' A5:1 F#5:1 E5:2')
    mel(kal, b1, BM, v=76)
    mel(kal, a2, AM, v=76)
    mel(kal, b2, BM, v=72)
    return Track('deep_end', 'Deep End', 'Underwater chill', Clock(78, 0.55, 0.25), s.t,
                 [keys, pad, kal, bass, kit], texture=bubbles, texture_db=-30, hall=4.0, hall_bright=0.7,
                 wow=0.6, lofi=0.3, seed=81)


# ======================================================================
# 9. Cool Hand: vibes and brushes, medium swing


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
    kit = Part('brush', GM_BRUSH, level=-7, rev=0.12, room=0.25, jitter=0.006, fx=[LowpassFilter(7000)])
    sw = Part('swirl', 'drums', level=-13, pan=-0.1, rev=0.12, room=0.2, jitter=0.008, opts={'swirl_len': 0.55})
    hits = {4: [(0, 0.9, 0.8), (1.5, 1.4, 1.0)], 2: [(0, 0.9, 0.85), (1.5, 0.45, 0.7)]}
    for i, sec in enumerate((intro, a1, b1, a2, b2, a3)):
        comp(piano, sec, hits if i % 2 else {4: [(0, 1.4, 0.9), (2.5, 1.2, 1.0)], 2: [(0, 1.4, 0.9)]},
             lo=50, hi=68, center=58, v=60, roll=0.01)
    for sec in (intro, a1, b1, a2, b2, a3):
        bassline(bass, sec, 'walk' if sec is not intro else 'two', lo=28, v=90)
    swing = {RIDE: 'o...o.g.o...o.g.', BRUSH_TAP: '....x.......x...', JAZZ_KICK: 'g.......g.......'}
    for sec in (a1, b1, a2, b2, a3):
        groove(kit, sec.start, 8, swing)
        groove(sw, sec.start, 8, {SWIRL: 'o...o...o...o...'})
    groove(sw, intro.start, 4, {SWIRL: 'o...o...o...o...'})
    groove(kit, intro.start, 4, {BRUSH_TAP: '....o.......o...'})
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
                 [piano, vibes, solo, bass, kit, sw], hall=2.4, wow=0.2, lofi=0.1, seed=91)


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


ALL = [late_deal, smoke_rings, nylon_sunday, ghost_light, rain_check, small_blind, riverboat, deep_end, cool_hand, golden_hour]
