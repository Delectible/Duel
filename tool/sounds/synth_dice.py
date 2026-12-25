"""Synthesizes the dice sounds and Mahjong's tiles being washed:

- dice_shake: a few dice rattled in a hand, as they're thrown.
- dice_land1-3: dice hitting the table, a bounce each, settling (the clip
  starts with the first hit).
- dice_cup: dice shaken in a leather cup (Liar's Dice).
- tiles: tiles washed around the table.

  python3 tool/sounds/synth_dice.py   # writes into assets/sounds/
"""
import os, subprocess, wave
import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'assets', 'sounds')
rng = np.random.default_rng(6)


def t(d):
    return np.arange(int(SR * d)) / SR


def hit(modes, dur, click=0.5):
    """An impact: decaying modes (freq, amp, decay) plus a tick of noise."""
    x = t(dur)
    out = np.zeros_like(x)
    for f, a, k in modes:
        out += a * np.sin(2 * np.pi * f * x + rng.uniform(0, 6.28)) * np.exp(-k * x)
    n = rng.normal(size=len(x)) * np.exp(-x * 900)
    n = np.convolve(n, np.ones(3) / 3, 'same')
    out += n * click
    fade = int(SR * 0.0006)
    out[:fade] *= np.linspace(0, 1, fade)
    return out


def clack(p):
    """Two dice knocking together: hard, bright, very short."""
    return hit([(2350 * p, 0.6, 210), (3900 * p, 0.45, 300), (6100 * p, 0.2, 420)], 0.05, 0.5)


def knock(p):
    """A die on a felted wooden table: the clack, and the wood under it."""
    a = hit([(1900 * p, 0.45, 190), (3300 * p, 0.3, 280)], 0.09, 0.45)
    b = hit([(310 * p, 0.7, 65), (540 * p, 0.35, 95)], 0.09, 0.1)
    return a + b


def tile(p):
    return hit([(1450 * p, 0.6, 150), (2700 * p, 0.35, 210), (420 * p, 0.25, 90)], 0.07, 0.35)


def place(sig, at, s, gain):
    i = int(at * SR)
    n = min(len(s), len(sig) - i)
    if n > 0:
        sig[i:i + n] += s[:n] * gain


def shake():
    sig = np.zeros(int(SR * 0.42))
    at = 0.0
    while at < 0.33:
        place(sig, at, clack(rng.uniform(0.82, 1.2)), rng.uniform(0.35, 1) * (1 - at))
        at += rng.uniform(0.016, 0.05)
    return sig


def land():
    sig = np.zeros(int(SR * 0.72))
    for d in range(4):
        p, at, g, gap = rng.uniform(0.85, 1.18), d * 0.042 + rng.uniform(0, 0.012), 1.0, rng.uniform(0.17, 0.24)
        for _ in range(4):
            place(sig, at, knock(p * rng.uniform(0.96, 1.04)), g * rng.uniform(0.8, 1))
            at += gap
            gap *= 0.5
            g *= 0.42
    return sig


def cup():
    """Back and forth: a burst of clacks at each end, in a leather cup."""
    sig = np.zeros(int(SR * 1.25))
    for k in range(9):
        base = k * 0.128
        for _ in range(6):
            place(sig, base + abs(rng.normal(0, 0.022)), clack(rng.uniform(0.7, 1.0)), rng.uniform(0.3, 0.8))
        place(sig, base, hit([(260, 0.8, 60), (690, 0.5, 80)], 0.09, 0.05), 0.7)
    # The leather soaks up the top end.
    return np.convolve(sig, np.hanning(9) / np.hanning(9).sum(), 'same')


def wash():
    sig = np.zeros(int(SR * 1.15))
    for _ in range(75):
        at = rng.uniform(0, 1.02)
        swell = 0.35 + 0.65 * np.sin(np.pi * min(1, at / 1.05)) ** 0.7
        place(sig, at, tile(rng.uniform(0.82, 1.25)), rng.uniform(0.15, 0.8) * swell)
    return sig


def save(name, sig, peak=0.8):
    sig = np.tanh(sig / np.abs(sig).max() * 1.4)
    sig = sig / np.abs(sig).max() * peak
    end = int(SR * 0.02)
    sig[-end:] *= np.linspace(1, 0, end)
    pcm = (sig * 32767).astype(np.int16)
    wav = os.path.join(OUT, name + '.wav')
    with wave.open(wav, 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes())
    subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-i', wav, '-codec:a', 'libmp3lame', '-b:a', '64k',
                    wav[:-4] + '.mp3'], check=True)
    os.remove(wav)


save('dice_shake', shake(), 0.6)
for i in range(3):
    save(f'dice_land{i + 1}', land())
save('dice_cup', cup(), 0.7)
save('tiles', wash(), 0.6)
