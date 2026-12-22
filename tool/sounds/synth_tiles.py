"""Synthesizes Mahjong's tile sounds: tile1-3.mp3, a thick tile set down on
others (a short knock, two bone-and-bamboo resonances, a low table note).

  python3 tool/sounds/synth_tiles.py   # writes into assets/sounds/
"""
import os, subprocess, wave
import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'assets', 'sounds')
rng = np.random.default_rng(72)


def t(d):
    return np.arange(int(SR * d)) / SR


def biquad_bp(x, f, q):
    w = 2 * np.pi * f / SR
    a = np.sin(w) / (2 * q)
    b0, b2 = a, -a
    a0, a1, a2 = 1 + a, -2 * np.cos(w), 1 - a
    y = np.zeros_like(x)
    x1 = x2 = y1 = y2 = 0.0
    for i, v in enumerate(x):
        o = (b0 * v + b2 * x2 - a1 * y1 - a2 * y2) / a0
        x2, x1, y2, y1 = x1, v, y1, o
        y[i] = o
    return y


def tile(pitch, dur=0.09):
    """One tile landing: lower and woodier than a chip, no ring."""
    n = rng.normal(size=int(SR * dur)) * np.exp(-t(dur) * 75)
    knock = biquad_bp(n, 1250 * pitch, 5) * 2.2
    body = biquad_bp(n, 2900 * pitch, 8) * 1.0
    low = np.sin(2 * np.pi * 190 * pitch * t(dur)) * np.exp(-t(dur) * 60) * 0.5
    click = np.zeros_like(n)
    click[:24] = rng.normal(size=24) * 0.5
    return knock + body + low + click


def save(name, sig):
    sig = sig / max(1e-6, np.abs(sig).max()) * 0.85
    pcm = (sig * 32767).astype(np.int16)
    wav = os.path.join(OUT, name + '.wav')
    with wave.open(wav, 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes())
    subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-i', wav, '-codec:a', 'libmp3lame', '-b:a', '64k',
                    wav[:-4] + '.mp3'], check=True)
    os.remove(wav)


for i, p in enumerate([0.92, 1.0, 1.1]):
    save(f'tile{i + 1}', tile(p))
