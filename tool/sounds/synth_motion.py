"""Synthesizes sounds for Duel's newer motion: the launch landing, a friend
arriving, a score rolling and a game pinned. Two or three takes on each
(a, b, c), soft and short like synth_round2.py's.

  python3 tool/sounds/synth_motion.py <dir>       # every take, to compare
  python3 tool/sounds/synth_motion.py --install   # the ones the app uses

Levels: a gentle peak, and each a little under win_small.mp3 (they play far
more often than a win).
"""
import os, subprocess, sys, wave
import numpy as np

SR = 44100
HERE = os.path.dirname(os.path.abspath(__file__))
ASSETS = os.path.join(HERE, '..', '..', 'assets', 'sounds')
rng = np.random.default_rng(73)


def t(d):
    return np.arange(int(SR * d)) / SR


def mix(length, *parts):
    out = np.zeros(int(SR * length))
    for start, sig in parts:
        i = int(SR * start)
        n = min(len(sig), len(out) - i)
        if n > 0:
            out[i:i + n] += sig[:n]
    return out


def lowpass(x, f):
    a = np.exp(-2 * np.pi * f / SR)
    y = np.zeros_like(x)
    p = 0.0
    for i, v in enumerate(x):
        p = (1 - a) * v + a * p
        y[i] = p
    return y


def env(x, attack, decay):
    return np.minimum(1, x / attack) * np.exp(-x * decay)


# --- Instruments ---------------------------------------------------------------

def kalimba(f, dur=0.5, amp=0.3):
    x = t(dur)
    s = np.sin(2 * np.pi * f * x) + 0.3 * np.sin(2 * np.pi * f * 5.4 * x) * np.exp(-x * 40) \
        + 0.15 * np.sin(2 * np.pi * f * 2 * x) * np.exp(-x * 8)
    return s * env(x, 0.003, 7) * amp


def felt(f, dur=0.12, amp=0.4):
    """Something small set down on felt."""
    x = t(dur)
    s = np.sin(2 * np.pi * f * x) + 0.3 * np.sin(2 * np.pi * f * 1.9 * x)
    n = rng.normal(size=len(x)) * np.exp(-x * 120) * 0.25
    return lowpass((s * np.exp(-x * 38) + n) * np.minimum(1, x / 0.0015), 2200) * amp


def thud(f=90, dur=0.35, amp=0.6):
    """A soft body landing: low, and gone quickly."""
    x = t(dur)
    fr = f * (1 + 0.7 * np.exp(-x * 25))
    return lowpass(np.sin(2 * np.pi * np.cumsum(fr) / SR) * env(x, 0.002, 12), 900) * amp


def pop(f, dur=0.14, amp=0.35, up=0.8):
    """A bubble: a sine gliding down (or up, [up] below 0)."""
    x = t(dur)
    fr = f * (1 + up * np.exp(-x * 60))
    return np.sin(2 * np.pi * np.cumsum(fr) / SR) * env(x, 0.003, 28) * amp


def clay(f=1900, amp=0.3):
    """A chip's edge, rounded off."""
    x = t(0.06)
    n = rng.normal(size=len(x)) * np.exp(-x * 140)
    return lowpass((n * 0.4 + np.sin(2 * np.pi * f * x) * np.exp(-x * 90) * 0.8) * np.minimum(1, x / 0.001),
                   4000) * amp


def flick(dur=0.11, amp=0.25):
    """A card's edge through the air."""
    x = t(dur)
    n = rng.normal(size=len(x))
    s = lowpass(n, 3200) - lowpass(n, 700)
    return s * np.sin(np.pi * np.clip(x / dur, 0, 1)) ** 2 * amp


C5, D5, E5, G5, A5, C6, E6 = 523.3, 587.3, 659.3, 784.0, 880.0, 1046.5, 1318.5

# When each letter of "Duel" comes down after the landing (LaunchSim).
FULL = [0.163, 0.238, 0.296, 0.367]
SHORT = [0.146, 0.192, 0.225, 0.271]


def landing(take, letters, small=False):
    # The thud is what headphones hear; the felt tap over it (230 Hz) is what
    # a phone's own speaker can.
    k = 0.8 if small else 1.0
    length = letters[-1] + 0.42
    notes = {
        'a': lambda j: felt([300, 340, 380, 450][j], amp=0.2),
        'b': lambda j: kalimba([C5, E5, G5, C6][j], 0.4, 0.17),
        'c': lambda j: pop([420, 500, 600, 760][j], amp=0.16),
    }[take]
    return mix(length, (0, thud(92, amp=0.5 * k)), (0, felt(230, amp=0.42 * k)),
               *[(at, notes(j)) for j, at in enumerate(letters)])


# name: (seconds, peak) and the takes.
SOUNDS = {
    'landing_full_a': (0.6, lambda: landing('a', FULL)),
    'landing_full_b': (0.6, lambda: landing('b', FULL)),
    'landing_full_c': (0.6, lambda: landing('c', FULL)),
    'landing_short_a': (0.5, lambda: landing('a', SHORT, True)),
    'landing_short_b': (0.5, lambda: landing('b', SHORT, True)),
    'landing_short_c': (0.5, lambda: landing('c', SHORT, True)),
    # Someone pulls up a chair.
    'arrive_a': (0.5, lambda: mix(0.3, (0, felt(230, amp=0.3)), (0.0, pop(520, amp=0.3)), (0.09, pop(780, amp=0.34)))),
    'arrive_b': (0.5, lambda: mix(0.55, (0, felt(260, amp=0.3)), (0.02, kalimba(G5, 0.5, 0.2)))),
    'arrive_c': (0.5, lambda: mix(0.3, (0, felt(330, amp=0.34)), (0.13, felt(390, amp=0.3)))),
    # As long as the number rolls (0.7 s, slowing down).
    'roll_a': (0.35, lambda: mix(0.72, *[(at, clay(1500 + 60 * i, 0.2 + 0.015 * i)) for i, at in
                                        enumerate([0, .045, .095, .155, .235, .345, .52])])),
    'roll_b': (0.35, lambda: mix(0.8, *[(at, pop(500 + 45 * i, 0.09, 0.16)) for i, at in
                                       enumerate([0, .06, .13, .22, .34, .52])])),
    # A pin pushed into the board.
    'pin_a': (0.5, lambda: mix(0.16, (0, clay(1500, 0.2)), (0.018, felt(240, amp=0.42)))),
    'pin_b': (0.5, lambda: mix(0.16, (0, pop(340, 0.15, 0.4)))),
    'pin_c': (0.5, lambda: mix(0.2, (0, flick(0.08, 0.5)), (0.07, felt(290, amp=0.36)))),
}

# What the app plays (lib/core/sound/sound.dart).
INSTALL = {'arrive_a': 'arrive', 'pin_a': 'pin'}


def save(path, sig, peak):
    sig = sig / max(1e-6, np.abs(sig).max()) * peak
    # In and out without a click.
    a, z = int(SR * 0.001), min(len(sig) // 3, int(SR * 0.03))
    sig[:a] *= np.linspace(0, 1, a)
    sig[-z:] *= np.linspace(1, 0, z)
    wav = path + '.wav'
    with wave.open(wav, 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((sig * 32767).astype(np.int16).tobytes())
    subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-i', wav, '-codec:a', 'libmp3lame', '-b:a', '64k',
                    '-map_metadata', '-1', path + '.mp3'], check=True)
    os.remove(wav)


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    if sys.argv[1] == '--install':
        for take, name in INSTALL.items():
            peak, make = SOUNDS[take]
            save(os.path.join(ASSETS, name), make(), peak)
        return
    os.makedirs(sys.argv[1], exist_ok=True)
    for name, (peak, make) in SOUNDS.items():
        save(os.path.join(sys.argv[1], name), make(), peak)


main()
