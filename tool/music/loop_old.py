"""Cuts a finished track (the five CC0 tracks we didn't write) into a seamless
loop: finds two moments where the music goes on the same way (the window
after the loop's end sounds like the window after its start), lines them up
to the sample, and crossfades a few milliseconds of what follows the end
into the start, so the end runs straight into the start.

    python3 tool/music/loop_old.py in.wav out.wav [--min 0.6]
"""

import argparse

import numpy as np
from scipy import signal as sig
from scipy.io import wavfile

HOP = 1024
WIN = 4.0  # seconds that must match after the start and after the end


def features(m, sr):
    f, t, z = sig.stft(m, sr, nperseg=4096, noverlap=4096 - HOP, boundary=None, padded=False)
    mag = np.abs(z)
    # log bands, 40 of them from 60 Hz to 12 kHz
    edges = np.geomspace(60, 12000, 41)
    bands = np.stack([mag[(f >= a) & (f < b)].sum(0) for a, b in zip(edges[:-1], edges[1:])])
    x = np.log1p(bands * 100).T
    x -= x.mean(1, keepdims=True)
    x /= np.linalg.norm(x, axis=1, keepdims=True) + 1e-9
    level = mag.sum(0)
    return x, level


def find_loop(m, sr, min_frac):
    x, level = features(m, sr)
    n = len(x)
    w = int(WIN * sr / HOP)
    smooth = np.convolve(level, np.ones(int(0.5 * sr / HOP)) / int(0.5 * sr / HOP), 'same')
    loud = smooth > 0.3 * np.median(smooth)
    # the loop must start and end where the track plays at full level
    ok = np.convolve(loud, np.ones(w), 'same') >= w - 1
    S = x @ x.T
    best = (-1, 0, 0)
    for L in range(int(min_frac * n), n - w):
        d = np.diagonal(S, L)  # sim(i, i + L)
        avg = np.convolve(d, np.ones(w) / w, 'valid')  # window starting at i
        for i in np.argsort(-avg)[:5]:
            if i + L + w < n and ok[i + w // 2] and ok[i + L + w // 2] and loud[i:i + L + w].mean() > 0.9:
                score = avg[i] + 0.02 * L / n  # longer loops win ties
                if score > best[0]:
                    best = (score, i, L)
                break
    if best[0] < 0:
        raise SystemExit('no loop found')
    return best


def onsets(m, sr, hop=64):
    f, t, z = sig.stft(m, sr, nperseg=1024, noverlap=1024 - hop, boundary=None, padded=False)
    mag = np.log1p(np.abs(z) * 100)
    flux = np.maximum(0, np.diff(mag, axis=1)).sum(0)
    flux -= np.convolve(flux, np.ones(128) / 128, 'same')
    return np.maximum(flux, 0)


def refine(m, s, e, sr):
    """Moves the end to where the rhythm after it lines up with the rhythm
    after the start (onsets over 8 s, to 1.5 ms), then to the nearest sample
    where the waveforms line up too."""
    hop = 64
    env = onsets(m, sr, hop)
    w, r = int(8 * sr / hop), int(0.06 * sr / hop)
    a = env[s // hop:s // hop + w]
    seg = env[e // hop - r:e // hop + r + w]
    c = sig.correlate(seg, a, 'valid')
    e = (e // hop - r + int(np.argmax(c))) * hop
    a = m[s:s + int(0.3 * sr)]
    r = 2 * hop
    seg = m[e - r:e + r + len(a)]
    c = sig.correlate(seg, a, 'valid')
    norm = np.sqrt(np.convolve(seg ** 2, np.ones(len(a)), 'valid')) * np.linalg.norm(a) + 1e-12
    k = int(np.argmax(c / norm))
    return e - r + k, float((c / norm)[k])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('inp')
    ap.add_argument('out')
    ap.add_argument('--min', type=float, default=0.6)
    ap.add_argument('--fade', type=float, default=0.03)
    ap.add_argument('--cut', type=float, nargs=2, metavar=('START', 'LENGTH'),
                    help='a track that already loops but has quiet edges: keep LENGTH seconds from START, '
                         'its cut-off tail ringing over the start')
    a = ap.parse_args()
    sr, y = wavfile.read(a.inp)
    y = y.astype(np.float64)
    if y.ndim == 1:
        y = np.stack([y, y], 1)
    if a.cut:
        s0, n0 = int(a.cut[0] * sr), int(a.cut[1] * sr)
        loop = y[s0:s0 + n0].copy()
        tail = y[s0 + n0:]
        loop[:len(tail)] += tail
        wavfile.write(a.out, sr, loop.astype(np.float32))
        print(f'{a.inp}: kept {a.cut[1]:.3f}s from {a.cut[0]:.3f}s of {len(y) / sr:.3f}s')
        return
    m = y.mean(1)
    score, i, L = find_loop(m, sr, a.min)
    s, e = i * HOP, (i + L) * HOP
    e, corr = refine(m, s, e, sr)
    f = int(a.fade * sr)
    loop = y[s:e].copy()
    ramp = np.linspace(0, 1, f)[:, None]
    # what would follow the end fades out over the start as the start fades in
    loop[:f] = y[s:s + f] * ramp + y[e:e + f] * (1 - ramp)
    wavfile.write(a.out, sr, loop.astype(np.float32))
    print(f'{a.inp}: loop {s / sr:.2f}s to {e / sr:.2f}s ({(e - s) / sr:.1f} of {len(m) / sr:.1f}s), '
          f'match {score:.3f}, waveform corr {corr:.3f}')


if __name__ == '__main__':
    main()
