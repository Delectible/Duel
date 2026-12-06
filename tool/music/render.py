"""Renders Duel's tracks: python3 tool/music/render.py [name ...] [--out DIR].

Writes music_<name>.mp3 (and a .wav) for each track into DIR."""

import argparse
import os
import sys
import tempfile
import time
from concurrent.futures import ProcessPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import engine  # noqa: E402
import tracks  # noqa: E402


def one(name, out, kbps):
    fn = next(f for f in tracks.ALL if f.__name__ == name)
    t0 = time.time()
    lines = []
    tr = fn()
    with tempfile.TemporaryDirectory() as d:
        x, L = engine.render(tr, d, log=lines.append)
    engine.write_wav(os.path.join(out, f'music_{tr.name}.wav'), x)
    engine.save_mp3(x, os.path.join(out, f'music_{tr.name}.mp3'), kbps)
    return f'{tr.title}: {L:.1f} s, {time.time() - t0:.0f} s to render\n' + '\n'.join(lines)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('names', nargs='*')
    ap.add_argument('--out', default='build/music')
    ap.add_argument('--kbps', type=int, default=128)
    ap.add_argument('--jobs', type=int, default=4)
    a = ap.parse_args()
    names = a.names or [f.__name__ for f in tracks.ALL]
    os.makedirs(a.out, exist_ok=True)
    for n in names:  # check the writing first (melody lengths, notes off the chords)
        print(n)
        next(f for f in tracks.ALL if f.__name__ == n)()
    with ProcessPoolExecutor(a.jobs) as ex:
        for r in ex.map(one, names, [a.out] * len(names), [a.kbps] * len(names)):
            print(r)


if __name__ == '__main__':
    main()
